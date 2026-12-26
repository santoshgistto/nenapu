package people

import (
	"database/sql"
	"errors"
	"sync"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/grouping"
	"nenapu/server/internal/spaces"
	"nenapu/server/internal/vectors"
)

// store holds each account's groups in memory. An account is loaded from
// the database when it is first needed.
type store struct {
	mu       sync.Mutex
	accounts map[string]*account
	ownerOf  map[string]string // by face, while its account is loaded
}

// account is changed by one request at a time, so that what is in memory
// and what is in the database stay the same.
type account struct {
	mu     sync.Mutex
	groups *grouping.Groups // nil until loaded, and after a failure
}

func newStore() *store {
	return &store{accounts: map[string]*account{}, ownerOf: map[string]string{}}
}

func (s *store) account(owner string) *account {
	s.mu.Lock()
	defer s.mu.Unlock()
	a := s.accounts[owner]
	if a == nil {
		a = &account{}
		s.accounts[owner] = a
	}
	return a
}

func (s *store) remember(owner string, faces []grouping.Face) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, f := range faces {
		s.ownerOf[f.ID] = owner
	}
}

// removed forgets a face whose photo was deleted.
func (s *store) removed(face string) {
	s.mu.Lock()
	owner, ok := s.ownerOf[face]
	delete(s.ownerOf, face)
	a := s.accounts[owner]
	s.mu.Unlock()
	if !ok || a == nil {
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.groups != nil {
		a.groups.Remove(face)
	}
}

func (s *store) forget(owner string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.accounts, owner)
	for face, o := range s.ownerOf {
		if o == owner {
			delete(s.ownerOf, face)
		}
	}
}

// read runs f on the account's groups, which it must not change.
func (s *store) read(app core.App, owner string, f func(*grouping.Groups) error) error {
	a := s.account(owner)
	a.mu.Lock()
	defer a.mu.Unlock()
	if err := s.load(app, owner, a); err != nil {
		return err
	}
	return f(a.groups)
}

// change runs f in one transaction, saves the people that faces were
// given, and removes people who have no faces left. When anything fails,
// nothing is kept, in the database or in memory.
func (s *store) change(app core.App, owner string, f func(tx core.App, g *grouping.Groups) ([]grouping.Change, error)) error {
	a := s.account(owner)
	a.mu.Lock()
	defer a.mu.Unlock()
	if err := s.load(app, owner, a); err != nil {
		return err
	}
	err := app.RunInTransaction(func(tx core.App) error {
		changes, err := f(tx, a.groups)
		if err != nil {
			return err
		}
		for _, c := range changes {
			if err := setPerson(tx, owner, c.Face, c.Person); err != nil {
				return err
			}
		}
		return removeEmpty(tx, owner)
	})
	if err != nil {
		a.groups = nil
	}
	return err
}

func (s *store) load(app core.App, owner string, a *account) error {
	if a.groups != nil {
		return nil
	}
	var rows []struct {
		ID     string  `db:"id"`
		Asset  string  `db:"asset"`
		Person string  `db:"person"`
		Pixels int     `db:"pixels"`
		Score  float64 `db:"score"`
		Vector string  `db:"vector"`
	}
	err := app.DB().
		NewQuery(`SELECT f.id, f.asset, f.person, f.pixels, f.score, f.vector
			FROM faces f INNER JOIN assets a ON a.id = f.asset
			WHERE a.owner = {:owner} AND f.model_id = {:model} ORDER BY f.id`).
		Bind(dbx.Params{"owner": owner, "model": CurrentModel}).
		All(&rows)
	if err != nil {
		return err
	}
	faces := make([]grouping.Face, 0, len(rows))
	for _, r := range rows {
		v, err := vectors.DecodeDim(r.Vector, grouping.Dim)
		if err != nil {
			app.Logger().Warn("Skipping an unreadable face", "face", r.ID, "error", err)
			continue
		}
		faces = append(faces, grouping.Face{
			ID: r.ID, Asset: r.Asset, Person: r.Person, Pixels: r.Pixels, Score: r.Score,
			Usable: grouping.Usable(r.Pixels, r.Score), Vector: v,
		})
	}

	var answers []struct {
		Person string `db:"person"`
		Face   string `db:"face"`
		Other  string `db:"other"`
	}
	err = app.DB().
		NewQuery(`SELECT n.person, n.face, n.other FROM people_answers n
			INNER JOIN people p ON p.id = n.person INNER JOIN spaces s ON s.id = p.space
			WHERE s.owner = {:owner}`).
		Bind(dbx.Params{"owner": owner}).
		All(&answers)
	if err != nil {
		return err
	}

	g := grouping.New(grouping.DefaultRules, core.GenerateDefaultRandomId)
	g.Load(faces)
	for _, n := range answers {
		if n.Face != "" {
			g.Refuse(n.Face, n.Person)
		} else {
			g.Apart(n.Person, n.Other)
		}
	}
	s.remember(owner, faces)
	a.groups = g
	return nil
}

// setPerson saves who a face belongs to, and creates a person who is new.
func setPerson(tx core.App, owner, face, person string) error {
	if person != "" {
		_, err := tx.FindRecordById("people", person)
		if errors.Is(err, sql.ErrNoRows) {
			err = createPerson(tx, owner, person, "")
		}
		if err != nil {
			return err
		}
	}
	_, err := tx.DB().Update("faces", dbx.Params{"person": person}, dbx.HashExp{"id": face}).Execute()
	return err
}

func createPerson(tx core.App, owner, id, name string) error {
	space, err := spaces.PersonalSpace(tx, owner)
	if err != nil {
		return err
	}
	col, err := tx.FindCollectionByNameOrId("people")
	if err != nil {
		return err
	}
	person := core.NewRecord(col)
	person.Id = id
	person.Set("space", space.Id)
	person.Set("name", name)
	return tx.Save(person)
}

func removeEmpty(tx core.App, owner string) error {
	var ids []string
	err := tx.DB().
		NewQuery(`SELECT p.id FROM people p INNER JOIN spaces s ON s.id = p.space
			WHERE s.owner = {:owner} AND NOT EXISTS (SELECT 1 FROM faces f WHERE f.person = p.id)`).
		Bind(dbx.Params{"owner": owner}).
		Column(&ids)
	if err != nil {
		return err
	}
	for _, id := range ids {
		if err := removeIfEmpty(tx, id); err != nil {
			return err
		}
	}
	return nil
}

func removeIfEmpty(tx core.App, person string) error {
	if person == "" {
		return nil
	}
	left, err := tx.CountRecords("faces", dbx.HashExp{"person": person})
	if err != nil || left > 0 {
		return err
	}
	record, err := tx.FindRecordById("people", person)
	if errors.Is(err, sql.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	return tx.Delete(record)
}

// deleteAll removes all faces, people and answers of an account, so that
// its photos can be looked at again.
func (s *store) deleteAll(app core.App, owner string) error {
	a := s.account(owner)
	a.mu.Lock()
	defer a.mu.Unlock()
	a.groups = nil
	return app.RunInTransaction(func(tx core.App) error {
		const mine = `(SELECT p.id FROM people p INNER JOIN spaces s ON s.id = p.space WHERE s.owner = {:owner})`
		for _, query := range []string{
			`DELETE FROM people_answers WHERE person IN ` + mine,
			`DELETE FROM hidden_memories WHERE person IN ` + mine,
			`DELETE FROM faces WHERE asset IN (SELECT id FROM assets WHERE owner = {:owner})`,
			`DELETE FROM people WHERE id IN ` + mine,
			`UPDATE assets SET face_state = '' WHERE owner = {:owner} AND face_state != ''`,
		} {
			if _, err := tx.DB().NewQuery(query).Bind(dbx.Params{"owner": owner}).Execute(); err != nil {
				return err
			}
		}
		return nil
	})
}
