// Command trygroups shows how faces would be grouped at different levels
// of strictness, as one web page. scripts/ai/try_faces.py runs it; it is
// not part of the server.
package main

import (
	"encoding/json"
	"fmt"
	"html/template"
	"os"
	"slices"

	"nenapu/server/internal/grouping"
	"nenapu/server/internal/vectors"
)

type input struct {
	Photos []struct {
		File  string `json:"file"`
		Faces []struct {
			Picture template.URL `json:"picture"`
			Pixels  int          `json:"pixels"`
			Score   float64      `json:"score"`
			Vector  string       `json:"vector"`
		} `json:"faces"`
	} `json:"photos"`
}

type shown struct {
	File    string
	Picture template.URL
}

type group struct {
	Number int
	Faces  []shown
}

type question struct {
	Likeness string
	A, B     int
	Left     []shown
	Right    []shown
}

type level struct {
	Join      string
	Chosen    bool
	Groups    []group
	Grouped   int
	Waiting   []shown
	Unusable  int
	Questions []question
}

func main() {
	if len(os.Args) != 3 {
		fmt.Fprintln(os.Stderr, "usage: trygroups faces.json page.html")
		os.Exit(2)
	}
	if err := run(os.Args[1], os.Args[2]); err != nil {
		fmt.Fprintln(os.Stderr, "trygroups:", err)
		os.Exit(1)
	}
}

func run(from, to string) error {
	raw, err := os.ReadFile(from)
	if err != nil {
		return err
	}
	var in input
	if err := json.Unmarshal(raw, &in); err != nil {
		return err
	}
	var levels []level
	for _, join := range []float32{0.50, 0.55, 0.60, 0.65} {
		l, err := try(in, join)
		if err != nil {
			return err
		}
		levels = append(levels, l)
	}
	out, err := os.Create(to)
	if err != nil {
		return err
	}
	defer out.Close()
	return page.Execute(out, levels)
}

func try(in input, join float32) (level, error) {
	rules := grouping.DefaultRules
	rules.Join = join
	people := 0
	g := grouping.New(rules, func() string { people++; return fmt.Sprintf("%06d", people) })

	l := level{Join: fmt.Sprintf("%.2f", join), Chosen: join == grouping.DefaultRules.Join}
	faces := map[string]shown{}
	person := map[string]string{}
	var order []string
	for p, photo := range in.Photos {
		var added []grouping.Face
		for i, f := range photo.Faces {
			v, err := vectors.DecodeDim(f.Vector, grouping.Dim)
			if err != nil {
				return l, fmt.Errorf("%s: %w", photo.File, err)
			}
			id := fmt.Sprintf("%06d-%03d", p, i)
			faces[id] = shown{photo.File, f.Picture}
			usable := grouping.Usable(f.Pixels, f.Score)
			if usable {
				order = append(order, id)
			} else {
				l.Unusable++
			}
			added = append(added, grouping.Face{ID: id, Asset: fmt.Sprint(p), Pixels: f.Pixels, Usable: usable, Vector: v})
		}
		for _, c := range g.Add(added) {
			person[c.Face] = c.Person
		}
	}

	members := map[string][]shown{}
	for _, id := range order {
		if p := person[id]; p != "" {
			members[p] = append(members[p], faces[id])
			l.Grouped++
		} else {
			l.Waiting = append(l.Waiting, faces[id])
		}
	}
	ids := make([]string, 0, len(members))
	for id := range members {
		ids = append(ids, id)
	}
	slices.SortFunc(ids, func(a, b string) int {
		if d := len(members[b]) - len(members[a]); d != 0 {
			return d
		}
		return slices.Compare([]byte(a), []byte(b))
	})
	number := map[string]int{}
	for i, id := range ids {
		number[id] = i + 1
		l.Groups = append(l.Groups, group{i + 1, members[id]})
	}
	for _, q := range g.Questions(nil, nil, 60) {
		l.Questions = append(l.Questions, question{
			fmt.Sprintf("%.2f", q.Likeness), number[q.Person], number[q.Other],
			first(members[q.Person], 4), first(members[q.Other], 4),
		})
	}
	return l, nil
}

func first(s []shown, n int) []shown { return s[:min(len(s), n)] }

var page = template.Must(template.New("").Parse(`<!DOCTYPE html>
<html lang="en"><meta charset="utf-8"><title>Nenapu: trying groups</title>
<meta name="viewport" content="width=device-width">
<style>
body{font:15px system-ui,sans-serif;margin:24px;background:#f1f7f5;color:#182e2b}
nav{position:sticky;top:0;background:#f1f7f5;padding:12px 0;z-index:1}
button{font:inherit;border:0;border-radius:99px;padding:10px 18px;margin:0 6px 6px 0;background:#e4eeea;color:inherit;cursor:pointer}
button[aria-pressed=true]{background:#006c60;color:#fff}
section{background:#fff;border-radius:18px;padding:16px;margin:12px 0}
h2{font-size:17px;margin:0 0 10px}h1{font-size:22px}
.f{display:flex;flex-wrap:wrap;gap:6px}.f img{width:84px;height:84px;object-fit:cover;border-radius:8px}
.q{display:flex;gap:18px;align-items:center;margin:10px 0;flex-wrap:wrap}.q img{width:64px;height:64px}
[hidden]{display:none}p{max-width:70ch;color:#566863}
</style>
<h1>Which level looks right?</h1>
<p>Each box is one person as Nenapu would group them. A person split over a few boxes is fine: that is one tap on "Same person?". Two people in one box is the mistake to look for, children and relatives first. Point at a face to see its file name. This page is only on your computer.</p>
<nav>{{range .}}<button data-l="{{.Join}}" aria-pressed="{{.Chosen}}">{{.Join}} · {{len .Groups}} people</button>{{end}}</nav>
{{range .}}<div id="l{{.Join}}" {{if not .Chosen}}hidden{{end}}>
<p>{{.Grouped}} faces in {{len .Groups}} groups, {{len .Waiting}} waiting, {{.Unusable}} too small or unclear.</p>
{{range .Groups}}<section><h2>Person {{.Number}} · {{len .Faces}}</h2><div class="f">{{range .Faces}}<img loading="lazy" src="{{.Picture}}" title="{{.File}}" alt="">{{end}}</div></section>{{end}}
{{if .Questions}}<section><h2>"Same person?" would be asked</h2>{{range .Questions}}<div class="q"><span class="f">{{range .Left}}<img src="{{.Picture}}" title="{{.File}}" alt="">{{end}}</span><b>{{.A}} = {{.B}}? <small>({{.Likeness}})</small></b><span class="f">{{range .Right}}<img src="{{.Picture}}" title="{{.File}}" alt="">{{end}}</span></div>{{end}}</section>{{end}}
{{if .Waiting}}<section><h2>Waiting: not in any group yet</h2><div class="f">{{range .Waiting}}<img loading="lazy" src="{{.Picture}}" title="{{.File}}" alt="">{{end}}</div></section>{{end}}
</div>{{end}}
<script>
const all=document.querySelectorAll("button");
all.forEach(b=>b.onclick=()=>all.forEach(o=>{const on=o===b;o.setAttribute("aria-pressed",on);document.getElementById("l"+o.dataset.l).hidden=!on}));
</script></html>
`))
