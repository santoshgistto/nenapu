// Package search answers "which of my photos look like this?" by
// comparing a query vector with every stored vector of the caller.
// It is plain arithmetic: the server runs no model.
package search

import (
	"database/sql"
	"errors"
	"sync"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"

	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/vectors"
)

// index keeps each account's vectors in memory. An account is loaded
// from the database the first time it searches and is kept current
// after that as vectors are stored and deleted.
type index struct {
	mu     sync.Mutex
	owners map[string]*library
	// ownerOf remembers which loaded library holds an asset, because
	// when an asset is deleted its record is gone by the time its
	// vector's deletion is reported.
	ownerOf map[string]string
}

func newIndex() *index {
	return &index{owners: map[string]*library{}, ownerOf: map[string]string{}}
}

// search returns owner's best matches for query and how many of the
// owner's photos are indexed.
func (ix *index) search(app core.App, owner string, query []float32, limit int) ([]Hit, int, error) {
	ix.mu.Lock()
	defer ix.mu.Unlock()
	lib, err := ix.loaded(app, owner)
	if err != nil {
		return nil, 0, err
	}
	return lib.top(query, limit), lib.len(), nil
}

// loaded returns owner's library, reading it from the database on
// first use. The caller holds ix.mu.
func (ix *index) loaded(app core.App, owner string) (*library, error) {
	if lib, ok := ix.owners[owner]; ok {
		return lib, nil
	}
	var rows []struct {
		Asset  string `db:"asset"`
		Vector string `db:"vector"`
	}
	err := app.DB().
		NewQuery(`SELECT e.asset AS asset, e.vector AS vector
			FROM embeddings e INNER JOIN assets a ON a.id = e.asset
			WHERE a.owner = {:owner} AND a.trashed_at = '' AND e.model_id = {:model}`).
		Bind(dbx.Params{"owner": owner, "model": embeddings.CurrentModel}).
		All(&rows)
	if err != nil {
		return nil, err
	}
	lib := newLibrary()
	for _, row := range rows {
		v, err := vectors.Decode(row.Vector)
		if err != nil {
			// Vectors are checked when stored; skip one that has
			// been damaged since rather than fail every search.
			app.Logger().Warn("Skipping an unreadable vector", "asset", row.Asset, "error", err)
			continue
		}
		lib.add(row.Asset, v)
		ix.ownerOf[row.Asset] = owner
	}
	ix.owners[owner] = lib
	return lib, nil
}

// stored records a newly stored vector, if its owner's library is in
// memory. Otherwise the next load picks it up from the database.
func (ix *index) stored(owner, asset string, v []float32) {
	ix.mu.Lock()
	defer ix.mu.Unlock()
	if lib, ok := ix.owners[owner]; ok {
		lib.add(asset, v)
		ix.ownerOf[asset] = owner
	}
}

// deleted forgets asset's vector.
func (ix *index) deleted(asset string) {
	ix.mu.Lock()
	defer ix.mu.Unlock()
	if owner, ok := ix.ownerOf[asset]; ok {
		ix.owners[owner].remove(asset)
		delete(ix.ownerOf, asset)
	}
}

// follow takes an asset out while it is in the trash, and back in after.
// It asks the database, because the record that was saved may have been
// read before somebody else moved the asset.
func (ix *index) follow(app core.App, asset string) error {
	ix.mu.Lock()
	defer ix.mu.Unlock()
	var row struct {
		Owner   string `db:"owner"`
		Trashed bool   `db:"trashed"`
	}
	err := app.DB().NewQuery(`SELECT owner, trashed_at != '' AS trashed FROM assets WHERE id = {:id}`).
		Bind(dbx.Params{"id": asset}).One(&row)
	if errors.Is(err, sql.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	lib, loaded := ix.owners[row.Owner]
	_, there := ix.ownerOf[asset]
	if !loaded || there == !row.Trashed {
		return nil
	}
	if row.Trashed {
		lib.remove(asset)
		delete(ix.ownerOf, asset)
		return nil
	}
	var stored string
	err = app.DB().NewQuery(`SELECT vector FROM embeddings WHERE asset = {:id} AND model_id = {:model}`).
		Bind(dbx.Params{"id": asset, "model": embeddings.CurrentModel}).Row(&stored)
	if errors.Is(err, sql.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	if v, err := vectors.Decode(stored); err == nil {
		lib.add(asset, v)
		ix.ownerOf[asset] = row.Owner
	}
	return nil
}
