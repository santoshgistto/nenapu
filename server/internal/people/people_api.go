package people

import (
	"database/sql"
	"encoding/json"
	"errors"
	"maps"
	"net/http"
	"slices"
	"strconv"
	"strings"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/router"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/types"

	"nenapu/server/internal/grouping"
)

// pageSize is how many of a person's photos are sent at a time.
const pageSize = 200

// errInvalid is a request that cannot be carried out as it is.
var errInvalid = errors.New("invalid")

type face struct {
	ID    string        `json:"id"`
	Box   types.JSONRaw `json:"box"`
	Asset *core.Record  `json:"asset"`
}

// place is where in a photo a person is.
type place struct {
	ID    string        `json:"id" db:"id"`
	Asset string        `json:"asset" db:"asset"`
	Box   types.JSONRaw `json:"box" db:"box"`
}

type cover struct {
	Face  string        `json:"face"`
	Box   types.JSONRaw `json:"box"`
	Asset *core.Record  `json:"asset"`
}

type person struct {
	ID     string `json:"id"`
	Name   string `json:"name"`
	Hidden bool   `json:"hidden"`
	Photos int    `json:"photos"`
	Cover  *cover `json:"cover"`
}

func (s *store) peopleRoutes(api *router.RouterGroup[*core.RequestEvent]) {
	api.GET("/people", func(e *core.RequestEvent) error {
		all, err := s.list(e.App, e.Auth.Id, "")
		if err != nil {
			return failed(e, err)
		}
		items := []*person{}
		for _, p := range all {
			if !p.Hidden || e.Request.URL.Query().Get("hidden") == "1" {
				items = append(items, p)
			}
		}
		return e.JSON(http.StatusOK, map[string]any{"items": items})
	})
	api.GET("/people/{id}", func(e *core.RequestEvent) error {
		return s.answerPerson(e, e.Request.PathValue("id"))
	})
	api.GET("/people/{id}/assets", listAssets)
	api.PATCH("/people/{id}", s.edit)
	api.POST("/people/{id}/join", s.join)
	api.POST("/people/{id}/not", s.notInPhotos)
	api.GET("/assets/{id}/faces", listFaces)
	api.PUT("/faces/{id}/person", s.putPerson)
}

// list returns the account's people who have photos: named ones first,
// then by how many. With an id, only that person.
//
// The cover is the chosen one while it is theirs, else the one that shows
// them best.
func (s *store) list(app core.App, owner, id string) (people []*person, err error) {
	err = s.read(app, owner, func(g *grouping.Groups) error {
		people, err = list(app, g, owner, id)
		return err
	})
	return people, err
}

func list(app core.App, g *grouping.Groups, owner, id string) ([]*person, error) {
	var rows []struct {
		ID     string        `db:"id"`
		Name   string        `db:"name"`
		Hidden bool          `db:"hidden"`
		Photos int           `db:"photos"`
		Face   string        `db:"face"`
		Box    types.JSONRaw `db:"box"`
		Asset  string        `db:"asset"`
		Chosen bool          `db:"chosen"`
	}
	err := app.DB().NewQuery(`
		SELECT p.id, p.name, p.hidden, c.photos, f.id AS face, f.box, f.asset, f.id = p.cover AS chosen
		FROM people p
		INNER JOIN spaces s ON s.id = p.space AND s.owner = {:owner}
		INNER JOIN (SELECT person, COUNT(DISTINCT asset) AS photos FROM faces
			INNER JOIN assets a ON a.id = asset AND a.trashed_at = ''
			WHERE person != '' GROUP BY person) c ON c.person = p.id
		INNER JOIN faces f ON f.id = (SELECT b.id FROM faces b
			INNER JOIN assets a ON a.id = b.asset AND a.trashed_at = ''
			WHERE b.person = p.id
			ORDER BY b.id = p.cover DESC, b.score >= 0.8 DESC, b.pixels DESC, b.id LIMIT 1)
		WHERE {:id} = '' OR p.id = {:id}
		ORDER BY p.name = '', c.photos DESC, p.name, p.id`).
		Bind(dbx.Params{"owner": owner, "id": id}).
		All(&rows)
	if err != nil {
		return nil, err
	}
	trashed, err := inTrash(app, owner)
	if err != nil {
		return nil, err
	}
	best := map[int]string{}
	for i, r := range rows {
		if face := g.Cover(r.ID, trashed); !r.Chosen && face != "" {
			best[i] = face
		}
	}
	records, err := app.FindRecordsByIds("faces", slices.Collect(maps.Values(best)))
	if err != nil {
		return nil, err
	}
	faces := make(map[string]*core.Record, len(records))
	for _, f := range records {
		faces[f.Id] = f
	}
	for i, id := range best {
		// Without it, for example deleted just now, the largest stays.
		if f := faces[id]; f != nil {
			rows[i].Face, rows[i].Asset = f.Id, f.GetString("asset")
			if err := f.UnmarshalJSONField("box", &rows[i].Box); err != nil {
				return nil, err
			}
		}
	}

	ids := make([]string, len(rows))
	for i, r := range rows {
		ids[i] = r.Asset
	}
	photos, err := assetsByID(app, ids)
	if err != nil {
		return nil, err
	}
	people := make([]*person, len(rows))
	for i, r := range rows {
		people[i] = &person{ID: r.ID, Name: r.Name, Hidden: r.Hidden, Photos: r.Photos}
		// Gone when it was deleted just now.
		if photo := photos[r.Asset]; photo != nil {
			people[i].Cover = &cover{Face: r.Face, Box: r.Box, Asset: photo}
		}
	}
	return people, nil
}

// inTrash returns which of the account's photos are in the trash. Their
// faces stay with their people, but are not shown.
func inTrash(app core.App, owner string) (map[string]bool, error) {
	var ids []string
	err := app.DB().NewQuery(`SELECT id FROM assets WHERE owner = {:owner} AND trashed_at != ''`).
		Bind(dbx.Params{"owner": owner}).Column(&ids)
	if err != nil {
		return nil, err
	}
	trashed := make(map[string]bool, len(ids))
	for _, id := range ids {
		trashed[id] = true
	}
	return trashed, nil
}

func assetsByID(app core.App, ids []string) (map[string]*core.Record, error) {
	records, err := app.FindRecordsByIds("assets", ids)
	if err != nil {
		return nil, err
	}
	byID := make(map[string]*core.Record, len(records))
	for _, r := range records {
		byID[r.Id] = r
	}
	return byID, nil
}

func (s *store) answerPerson(e *core.RequestEvent, id string) error {
	if id == "" {
		return failed(e, sql.ErrNoRows)
	}
	found, err := s.list(e.App, e.Auth.Id, id)
	if err == nil && len(found) == 0 {
		err = sql.ErrNoRows
	}
	if err != nil {
		return failed(e, err)
	}
	return e.JSON(http.StatusOK, found[0])
}

// ownPerson finds one of the caller's people; any other is not found.
func ownPerson(app core.App, owner, id string) (*core.Record, error) {
	record, err := app.FindRecordById("people", id)
	if err != nil {
		return nil, err
	}
	space, err := app.FindRecordById("spaces", record.GetString("space"))
	if err != nil {
		return nil, err
	}
	if space.GetString("owner") != owner {
		return nil, sql.ErrNoRows
	}
	return record, nil
}

func ownFace(app core.App, owner, id string) (*core.Record, error) {
	record, err := app.FindRecordById("faces", id)
	if err != nil {
		return nil, err
	}
	if _, err := ownAsset(app, owner, record.GetString("asset")); err != nil {
		return nil, err
	}
	return record, nil
}

// listAssets sends a person's photos, newest first as in the timeline,
// and beside them where in each photo the person is.
func listAssets(e *core.RequestEvent) error {
	page := 1
	if raw := e.Request.URL.Query().Get("page"); raw != "" {
		var err error
		if page, err = strconv.Atoi(raw); err != nil || page < 1 || page > 1_000_000 {
			return e.BadRequestError("page must be a number from 1.", nil)
		}
	}
	p, err := ownPerson(e.App, e.Auth.Id, e.Request.PathValue("id"))
	if err != nil {
		return failed(e, err)
	}
	var ids []string
	err = e.App.DB().NewQuery(`SELECT a.id FROM assets a
			WHERE a.trashed_at = '' AND a.id IN (SELECT asset FROM faces WHERE person = {:person})
			ORDER BY COALESCE(NULLIF(a.taken_at, ''), a.created) DESC, a.id
			LIMIT {:limit} OFFSET {:offset}`).
		Bind(dbx.Params{"person": p.Id, "limit": pageSize + 1, "offset": (page - 1) * pageSize}).
		Column(&ids)
	if err != nil {
		return failed(e, err)
	}
	more := len(ids) > pageSize
	ids = ids[:min(len(ids), pageSize)]
	photos, err := assetsByID(e.App, ids)
	if err != nil {
		return failed(e, err)
	}
	items := make([]*core.Record, 0, len(ids))
	for _, id := range ids {
		if photo := photos[id]; photo != nil {
			items = append(items, photo)
		}
	}
	places := []*place{}
	among := make([]any, len(ids))
	for i, id := range ids {
		among[i] = id
	}
	err = e.App.DB().Select("id", "asset", "box").From("faces").
		Where(dbx.HashExp{"person": p.Id, "asset": among}).
		OrderBy("pixels DESC", "id").All(&places)
	if err != nil {
		return failed(e, err)
	}
	return e.JSON(http.StatusOK, map[string]any{"items": items, "faces": places, "more": more})
}

func (s *store) edit(e *core.RequestEvent) error {
	var form struct {
		Name   *string `json:"name"`
		Hidden *bool   `json:"hidden"`
		Cover  *string `json:"cover"`
	}
	if err := e.BindBody(&form); err != nil {
		return e.BadRequestError("The request must be JSON.", err)
	}
	id := e.Request.PathValue("id")
	err := e.App.RunInTransaction(func(tx core.App) error {
		p, err := ownPerson(tx, e.Auth.Id, id)
		if err != nil {
			return err
		}
		if form.Name != nil {
			name := strings.TrimSpace(*form.Name)
			if len([]rune(name)) > MaxName {
				return errInvalid
			}
			p.Set("name", name)
		}
		if form.Hidden != nil {
			p.Set("hidden", *form.Hidden)
		}
		if form.Cover != nil {
			f, err := ownFace(tx, e.Auth.Id, *form.Cover)
			if err != nil {
				return err
			}
			if f.GetString("person") != id {
				return sql.ErrNoRows
			}
			p.Set("cover", f.Id)
		}
		return tx.Save(p)
	})
	if err != nil {
		return failed(e, err)
	}
	return s.answerPerson(e, id)
}

func (s *store) join(e *core.RequestEvent) error {
	var form struct {
		From string `json:"from"`
	}
	if err := e.BindBody(&form); err != nil {
		return e.BadRequestError("The request must be JSON with from.", err)
	}
	into := e.Request.PathValue("id")
	err := s.change(e.App, e.Auth.Id, func(tx core.App, g *grouping.Groups) ([]grouping.Change, error) {
		return joinPeople(tx, g, e.Auth.Id, form.From, into)
	})
	if err != nil {
		return failed(e, err)
	}
	return s.answerPerson(e, into)
}

// joinPeople moves everything of from to into. The name of into stays,
// unless it has none.
func joinPeople(tx core.App, g *grouping.Groups, owner, from, into string) ([]grouping.Change, error) {
	if from == into {
		return nil, errInvalid
	}
	target, err := ownPerson(tx, owner, into)
	if err != nil {
		return nil, err
	}
	gone, err := ownPerson(tx, owner, from)
	if err != nil {
		return nil, err
	}
	if target.GetString("name") == "" && gone.GetString("name") != "" {
		target.Set("name", gone.GetString("name"))
		if err := tx.Save(target); err != nil {
			return nil, err
		}
	}
	for _, query := range []string{
		`UPDATE faces SET person = {:into} WHERE person = {:from}`,
		// What is already answered about into is left where it is, and
		// goes with the person.
		`UPDATE OR IGNORE people_answers SET person = {:into} WHERE person = {:from}`,
		`UPDATE OR IGNORE people_answers SET other = {:into} WHERE other = {:from}`,
		`DELETE FROM people_answers WHERE person = other`,
		// Who was sent away from memories stays away.
		`UPDATE OR IGNORE hidden_memories SET person = {:into} WHERE person = {:from}`,
	} {
		if _, err := tx.DB().NewQuery(query).Bind(dbx.Params{"from": from, "into": into}).Execute(); err != nil {
			return nil, err
		}
	}
	return g.Join(from, into), nil
}

// maxWrongPhotos is how many are looked up in one go. Nobody else can
// change anything meanwhile.
const maxWrongPhotos = 500

// notInPhotos takes a person out of photos, and remembers it.
func (s *store) notInPhotos(e *core.RequestEvent) error {
	var form struct {
		Assets []string `json:"assets"`
	}
	if err := e.BindBody(&form); err != nil {
		return e.BadRequestError("The request must be JSON with assets.", err)
	}
	if len(form.Assets) > maxWrongPhotos {
		return e.BadRequestError("At most 500 photos at once.", nil)
	}
	id := e.Request.PathValue("id")
	err := s.change(e.App, e.Auth.Id, func(tx core.App, g *grouping.Groups) ([]grouping.Change, error) {
		if _, err := ownPerson(tx, e.Auth.Id, id); err != nil {
			return nil, err
		}
		var wrong []string
		for _, asset := range form.Assets {
			var ids []string
			err := tx.DB().Select("id").From("faces").
				Where(dbx.HashExp{"person": id, "asset": asset}).Column(&ids)
			if err != nil {
				return nil, err
			}
			wrong = append(wrong, ids...)
		}
		return takeOut(tx, g, wrong, id)
	})
	if err != nil {
		return failed(e, err)
	}
	return e.NoContent(http.StatusNoContent)
}

// takeOut removes faces from a person and remembers that they are
// somebody else.
func takeOut(tx core.App, g *grouping.Groups, faces []string, person string) ([]grouping.Change, error) {
	for _, f := range faces {
		if err := refuse(tx, g, f, person); err != nil {
			return nil, err
		}
		if err := setPerson(tx, "", f, ""); err != nil {
			return nil, err
		}
	}
	var changes []grouping.Change
	for _, f := range faces {
		changes = append(changes, g.Set(f, "")...)
	}
	return changes, nil
}

func refuse(tx core.App, g *grouping.Groups, face, person string) error {
	g.Refuse(face, person)
	return remember(tx, person, face, "")
}

// remember saves a No. Saying it twice is fine.
func remember(tx core.App, person, face, other string) error {
	known, err := tx.CountRecords("people_answers", dbx.HashExp{"person": person, "face": face, "other": other})
	if err != nil || known > 0 {
		return err
	}
	col, err := tx.FindCollectionByNameOrId("people_answers")
	if err != nil {
		return err
	}
	answer := core.NewRecord(col)
	answer.Set("person", person)
	answer.Set("face", face)
	answer.Set("other", other)
	return tx.Save(answer)
}

func listFaces(e *core.RequestEvent) error {
	photo, err := ownAsset(e.App, e.Auth.Id, e.Request.PathValue("id"))
	if err != nil {
		return failed(e, err)
	}
	var rows []struct {
		ID     string        `db:"id"`
		Box    types.JSONRaw `db:"box"`
		Person string        `db:"person"`
		Name   string        `db:"name"`
	}
	err = e.App.DB().NewQuery(`SELECT f.id, f.box, f.person, COALESCE(p.name, '') AS name
			FROM faces f LEFT JOIN people p ON p.id = f.person
			WHERE f.asset = {:asset} ORDER BY f.pixels DESC, f.id`).
		Bind(dbx.Params{"asset": photo.Id}).
		All(&rows)
	if err != nil {
		return failed(e, err)
	}
	items := make([]map[string]any, len(rows))
	for i, r := range rows {
		items[i] = faceAnswer(r.ID, r.Box, r.Person, r.Name)
	}
	return e.JSON(http.StatusOK, map[string]any{"items": items})
}

func faceAnswer(id string, box types.JSONRaw, person, name string) map[string]any {
	answer := map[string]any{"id": id, "box": box, "person": nil}
	if person != "" {
		answer["person"] = map[string]string{"id": person, "name": name}
	}
	return answer
}

// putPerson says by hand who a face is.
func (s *store) putPerson(e *core.RequestEvent) error {
	var form struct {
		Person json.RawMessage `json:"person"`
		Name   string          `json:"name"`
	}
	if err := e.BindBody(&form); err != nil {
		return e.BadRequestError("The request must be JSON with person or name.", err)
	}
	name, nobody, person := strings.TrimSpace(form.Name), string(form.Person) == "null", ""
	if len(form.Person) > 0 && !nobody {
		if err := json.Unmarshal(form.Person, &person); err != nil || person == "" {
			return failed(e, errInvalid)
		}
	}
	if !nobody && (person == "") == (name == "") || len([]rune(name)) > MaxName {
		return failed(e, errInvalid)
	}
	id := e.Request.PathValue("id")
	err := s.change(e.App, e.Auth.Id, func(tx core.App, g *grouping.Groups) ([]grouping.Change, error) {
		f, err := ownFace(tx, e.Auth.Id, id)
		if err != nil {
			return nil, err
		}
		if nobody {
			before := f.GetString("person")
			if before == "" {
				return nil, nil
			}
			return takeOut(tx, g, []string{id}, before)
		}
		if person == "" {
			person = core.GenerateDefaultRandomId()
			if err := createPerson(tx, e.Auth.Id, person, name); err != nil {
				return nil, err
			}
		}
		return putFace(tx, g, e.Auth.Id, f, person)
	})
	if err != nil {
		return failed(e, err)
	}
	f, err := e.App.FindRecordById("faces", id)
	if err != nil {
		return failed(e, err)
	}
	var box types.JSONRaw
	if err := f.UnmarshalJSONField("box", &box); err != nil {
		return failed(e, err)
	}
	who := f.GetString("person")
	called := ""
	if who != "" {
		p, err := e.App.FindRecordById("people", who)
		if err != nil {
			return failed(e, err)
		}
		called = p.GetString("name")
	}
	return e.JSON(http.StatusOK, faceAnswer(id, box, who, called))
}

// putFace gives a face to a person by hand. Whoever had it before is not
// suggested for it again.
func putFace(tx core.App, g *grouping.Groups, owner string, f *core.Record, person string) ([]grouping.Change, error) {
	if _, err := ownPerson(tx, owner, person); err != nil {
		return nil, err
	}
	if before := f.GetString("person"); before != "" && before != person {
		if err := refuse(tx, g, f.Id, before); err != nil {
			return nil, err
		}
	}
	if _, err := tx.DB().Delete("people_answers", dbx.HashExp{"face": f.Id, "person": person}).Execute(); err != nil {
		return nil, err
	}
	if err := setPerson(tx, owner, f.Id, person); err != nil {
		return nil, err
	}
	return g.Set(f.Id, person), nil
}
