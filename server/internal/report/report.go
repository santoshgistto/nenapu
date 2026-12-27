// Package report prints how a server is doing, for somebody who helps.
package report

import (
	"fmt"
	"io"
	"regexp"
	"runtime"
	"strings"
	"time"

	"ganigeorgiev.com/pocketbase/dbx"
	"ganigeorgiev.com/pocketbase/pocketbase/core"
	"github.com/spf13/cobra"

	"nenapu/server/internal/disk"
	"nenapu/server/internal/version"
)

// private is what is taken out of an error before it is printed.
var private = []struct {
	pattern *regexp.Regexp
	word    string
}{
	{regexp.MustCompile("\"[^\"]*\"|'[^']*'|`[^`]*`"), "[text]"},
	{regexp.MustCompile(`[A-Za-z][\w+.-]*://\S+`), "[address]"},
	{regexp.MustCompile(`\S+@\S+`), "[email]"},
	{regexp.MustCompile(`\b\d{1,3}(\.\d{1,3}){3}(:\d+)?\b`), "[address]"},
	{regexp.MustCompile(`\[?([0-9a-fA-F]{0,4}:){3,}[0-9a-fA-F:.]*\]?`), "[address]"},
	{regexp.MustCompile(`(/[^\s/:,;()]+){2,}/?`), "[path]"},
	{regexp.MustCompile(`\b\w*\d\w{12,}\b`), "[id]"},
}

func withoutPrivate(text string) string {
	for _, p := range private {
		text = p.pattern.ReplaceAllString(text, p.word)
	}
	return strings.Join(strings.Fields(text), " ")
}

// Commands is for whoever runs the machine.
func Commands(app core.App) []*cobra.Command {
	return []*cobra.Command{{
		Use:   "report",
		Short: "Prints how the server is doing, to send along with a problem",
		Long: "Prints versions, how much is stored and the last errors. It has no names, emails, addresses or file names. " +
			"Read it before you share it.",
		Args:         cobra.NoArgs,
		SilenceUsage: true,
		RunE: func(cmd *cobra.Command, _ []string) error {
			return Write(cmd.OutOrStdout(), app)
		},
	}}
}

// Write prints the report.
func Write(out io.Writer, app core.App) error {
	if _, err := app.FindCollectionByNameOrId("assets"); err != nil {
		return fmt.Errorf("there is no library in %s; say where it is with --dir", app.DataDir())
	}
	fmt.Fprintf(out, "Server %s, %s/%s, %d processors\n", version.Version, runtime.GOOS, runtime.GOARCH, runtime.NumCPU())
	if room, err := disk.Of(app.DataDir()); err == nil {
		fmt.Fprintf(out, "Disk: %d of %d GB free\n", room.Free/1e9, room.Total/1e9)
	}
	for _, count := range []struct {
		what, table string
		where       dbx.Expression
	}{
		{"Accounts", "users", nil},
		{"Photos", "assets", dbx.HashExp{"kind": "photo"}},
		{"Videos", "assets", dbx.HashExp{"kind": "video"}},
		{"Photos without a preview", "assets", dbx.HashExp{"preview": "", "kind": "photo"}},
		{"Videos without a preview", "assets", dbx.HashExp{"preview": "", "kind": "video"}},
		{"In the trash", "assets", dbx.NewExp("trashed_at != ''")},
		{"With a place", "assets", dbx.NewExp("lat != 0 OR lon != 0")},
		{"Indexed for search", "embeddings", nil},
		{"Faces", "faces", nil},
		{"People", "people", nil},
		{"Albums", "albums", nil},
	} {
		where := []dbx.Expression{}
		if count.where != nil {
			where = append(where, count.where)
		}
		n, err := app.CountRecords(count.table, where...)
		if err != nil {
			fmt.Fprintf(out, "%s: %s\n", count.what, withoutPrivate(err.Error()))
			continue
		}
		fmt.Fprintf(out, "%s: %d\n", count.what, n)
	}

	var logs []*core.Log
	err := app.LogQuery().AndWhere(dbx.NewExp("level >= 8")).OrderBy("created DESC").Limit(200).All(&logs)
	if err != nil {
		fmt.Fprintf(out, "\nThe errors could not be read: %s\n", withoutPrivate(err.Error()))
		return nil
	}
	seen := map[string]int{}
	var order []string
	last := map[string]time.Time{}
	for _, log := range logs {
		text := withoutPrivate(log.Message)
		for _, key := range []string{"status", "error", "details"} {
			if value, ok := log.Data[key]; ok {
				text += " | " + withoutPrivate(fmt.Sprint(value))
			}
		}
		if len(text) > 300 {
			text = strings.ToValidUTF8(text[:300], "")
		}
		if seen[text]++; seen[text] == 1 {
			order = append(order, text)
			last[text] = log.Created.Time()
		}
	}
	if len(order) == 0 {
		fmt.Fprintln(out, "\nNo errors")
		return nil
	}
	fmt.Fprintln(out, "\nErrors, the last one first:")
	for i, text := range order {
		if i == 20 {
			break
		}
		fmt.Fprintf(out, "%s %d × %s\n", last[text].UTC().Format("2006-01-02 15:04"), seen[text], text)
	}
	return nil
}
