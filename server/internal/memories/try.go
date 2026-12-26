package memories

import (
	"bytes"
	_ "embed"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"html/template"
	"image"
	"image/jpeg"
	"os"
	"slices"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"ganigeorgiev.com/pocketbase/pocketbase/tools/filesystem"
	"github.com/spf13/cobra"
	"golang.org/x/image/draw"

	"nenapu/server/internal/embeddings"
	"nenapu/server/internal/grouping"
	"nenapu/server/internal/memories/pick"
)

//go:embed try.html
var tryPage string

// tryDays is how many days the page shows, tryFewest how many photos make
// a day worth trying when there are enough of those.
const (
	tryDays   = 20
	tryFewest = 8
	// tryMost keeps the page small: of a longer day the first ones.
	tryMost = 120
)

// Commands is for finding out which photos are a good choice.
func Commands(app core.App) []*cobra.Command {
	var email string
	try := &cobra.Command{
		Use:   "try-memories PAGE.html",
		Short: "Shows which photos memories would choose, at three settings",
		Long: "Writes one page with small copies of photos from 20 days, to look at in a browser on this machine. " +
			"It only reads your photos, and sends nothing anywhere.",
		Args:         cobra.ExactArgs(1),
		SilenceUsage: true,
		RunE: func(cmd *cobra.Command, args []string) error {
			if _, err := app.FindCollectionByNameOrId(hiddenCollection); err != nil {
				return errors.New("start this version of the server once, then try again")
			}
			owner, err := tryOwner(app, email)
			if err != nil {
				return err
			}
			page, err := try(app, owner)
			if err != nil {
				return err
			}
			var out bytes.Buffer
			if err := template.Must(template.New("").Parse(tryPage)).Execute(&out, page); err != nil {
				return err
			}
			// Nobody else on this machine should read it.
			if err := os.WriteFile(args[0], out.Bytes(), 0o600); err != nil {
				return err
			}
			fmt.Fprintf(cmd.OutOrStdout(), "%s\nWrote %d days to %s. Open it in a browser.\n", page.About, len(page.Days), args[0])
			return nil
		},
	}
	try.Flags().StringVar(&email, "email", "", "whose photos; without it, the account with the most")
	return []*cobra.Command{try}
}

func tryOwner(app core.App, email string) (string, error) {
	if email != "" {
		user, err := app.FindAuthRecordByEmail("users", email)
		if err != nil {
			return "", fmt.Errorf("there is no account with the email %s", email)
		}
		return user.Id, nil
	}
	var owner string
	err := app.DB().NewQuery(`SELECT owner FROM assets GROUP BY owner ORDER BY COUNT(*) DESC, owner LIMIT 1`).Row(&owner)
	if gone(err) {
		return "", errors.New("there are no photos yet")
	}
	return owner, err
}

type tryResult struct {
	About string
	Days  []tryDay
	// Numbers are the measurements, without pictures or names, for setting
	// the limits.
	Numbers string
}

type tryDay struct {
	Number   int
	Date     string
	Photos   int
	Settings []trySetting
}

type trySetting struct {
	Letter string
	Chosen []tryPhoto
	Left   []tryPhoto
}

type tryPhoto struct {
	Picture template.URL
	Cover   bool
	Why     string
}

func try(app core.App, owner string) (*tryResult, error) {
	// The clock of the machine the server is on, usually the same as at
	// home.
	_, seconds := time.Now().Zone()
	l := library{app: app, owner: owner, offset: time.Duration(seconds) * time.Second, limits: pick.Tried[0]}

	var about struct {
		All     int `db:"all_of_them"`
		Dated   int `db:"dated"`
		Placed  int `db:"placed"`
		Indexed int `db:"indexed"`
		Faces   int `db:"faces"`
		Named   int `db:"named"`
	}
	err := app.DB().NewQuery(`
		SELECT COUNT(*) AS all_of_them, COALESCE(SUM(taken_at != ''), 0) AS dated,
			COALESCE(SUM(lat != 0 OR lon != 0), 0) AS placed,
			COALESCE(SUM(EXISTS (SELECT 1 FROM embeddings e WHERE e.asset = a.id AND e.model_id = {:model})), 0) AS indexed,
			COALESCE(SUM(EXISTS (SELECT 1 FROM faces f WHERE f.asset = a.id AND f.pixels >= {:pixels})), 0) AS faces,
			COALESCE(SUM(EXISTS (SELECT 1 FROM faces f INNER JOIN people p ON p.id = f.person WHERE f.asset = a.id AND p.name != '')), 0) AS named
		FROM assets a WHERE owner = {:owner} AND trashed_at = ''`).
		Bind(dbx.Params{"owner": owner, "model": embeddings.CurrentModel, "pixels": grouping.MinPixels}).One(&about)
	if err != nil {
		return nil, err
	}
	result := &tryResult{About: fmt.Sprintf(
		"%d photos and videos: %d with a date, %d with a place, %d in the search index, %d with a face, %d with somebody named.",
		about.All, about.Dated, about.Placed, about.Indexed, about.Faces, about.Named)}

	full, err := l.fullDays()
	if err != nil {
		return nil, err
	}
	files, err := app.NewFilesystem()
	if err != nil {
		return nil, err
	}
	defer files.Close()
	pictures := map[string]template.URL{}
	numbers := map[string]any{"about": about}
	var measured []any
	for i, day := range full {
		photos, err := l.between(days{day, day})
		if err != nil {
			return nil, err
		}
		photos = photos[:min(len(photos), tryMost)]
		shown := tryDay{Number: i + 1, Date: day.Format("2 January 2006"), Photos: len(photos)}
		var counts []any
		for n, limits := range pick.Tried {
			chosen, cover, left := pick.Explain(photos, perCard, limits)
			setting := trySetting{Letter: string(rune('A' + n))}
			for _, p := range chosen {
				setting.Chosen = append(setting.Chosen, tryPhoto{Picture: picture(app, files, pictures, p.ID), Cover: p.ID == cover})
			}
			tally := map[string]any{"chosen": len(chosen)}
			for _, p := range left {
				why := string(p.Why)
				if p.Measure != 0 {
					why = fmt.Sprintf("%s (%.3f)", why, p.Measure)
				}
				setting.Left = append(setting.Left, tryPhoto{Picture: picture(app, files, pictures, p.ID), Why: why})
				list, _ := tally[string(p.Why)].([]string)
				tally[string(p.Why)] = append(list, fmt.Sprintf("%.3f", p.Measure))
			}
			counts = append(counts, tally)
			shown.Settings = append(shown.Settings, setting)
		}
		measured = append(measured, map[string]any{"day": i + 1, "photos": len(photos), "settings": counts})
		result.Days = append(result.Days, shown)
	}
	numbers["days"] = measured
	text, err := json.Marshal(numbers)
	result.Numbers = string(text)
	return result, err
}

// fullDays returns days with many photos, from all over the library, oldest
// first.
func (l *library) fullDays() ([]time.Time, error) {
	var rows []struct {
		Day   string `db:"day"`
		Count int    `db:"count"`
	}
	err := l.app.DB().NewQuery(`SELECT date(taken_at, {:offset}) AS day, COUNT(*) AS count FROM assets
		WHERE owner = {:owner} AND taken_at != '' AND trashed_at = '' GROUP BY 1 HAVING day IS NOT NULL AND count >= {:fewest} ORDER BY 1`).
		Bind(dbx.Params{"owner": l.owner, "fewest": fewest, "offset": fmt.Sprintf("%+d seconds", int(l.offset.Seconds()))}).All(&rows)
	if err != nil {
		return nil, err
	}
	enough := tryFewest
	for ; enough > fewest; enough-- {
		n := 0
		for _, r := range rows {
			if r.Count >= enough {
				n++
			}
		}
		if n >= tryDays {
			break
		}
	}
	var all []time.Time
	for _, r := range rows {
		if day, err := time.Parse(time.DateOnly, r.Day); err == nil && r.Count >= enough {
			all = append(all, day)
		}
	}
	if len(all) <= tryDays {
		return all, nil
	}
	var some []time.Time
	for i := range tryDays {
		some = append(some, all[i*(len(all)-1)/(tryDays-1)])
	}
	return slices.Compact(some), nil
}

// picture is a small copy of a photo, to be put into the page itself.
// Empty when there is none.
func picture(app core.App, files *filesystem.System, known map[string]template.URL, id string) template.URL {
	if url, ok := known[id]; ok {
		return url
	}
	small, err := shrink(app, files, id)
	if err != nil {
		app.Logger().Warn("No small copy of a photo", "asset", id, "error", err)
	}
	var url template.URL
	if small != nil {
		url = template.URL("data:image/jpeg;base64," + base64.StdEncoding.EncodeToString(small))
	}
	known[id] = url
	return url
}

func shrink(app core.App, files *filesystem.System, id string) ([]byte, error) {
	r, err := app.FindRecordById("assets", id)
	if err != nil || r.GetString("preview") == "" {
		return nil, err
	}
	file, err := files.GetReader(r.BaseFilesPath() + "/" + r.GetString("preview"))
	if err != nil {
		return nil, err
	}
	defer file.Close()
	large, err := jpeg.Decode(file)
	if err != nil {
		return nil, err
	}
	const edge = 220
	size := large.Bounds().Size()
	scale := min(1, float64(edge)/float64(min(size.X, size.Y)))
	small := image.NewRGBA(image.Rect(0, 0, max(1, int(float64(size.X)*scale)), max(1, int(float64(size.Y)*scale))))
	draw.ApproxBiLinear.Scale(small, small.Bounds(), large, large.Bounds(), draw.Src, nil)
	var out bytes.Buffer
	err = jpeg.Encode(&out, small, &jpeg.Options{Quality: 75})
	return out.Bytes(), err
}
