// Command trygroups shows how faces would be grouped at different levels
// of strictness, as one web page. scripts/ai/try_faces.py runs it; it is
// not part of the server.
package main

import (
	"encoding/json"
	"fmt"
	"html/template"
	"os"

	"nenapu/server/internal/grouping"
	"nenapu/server/internal/trial"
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
	photos := make([][]trial.Face, len(in.Photos))
	var faces []shown
	for i, photo := range in.Photos {
		for _, f := range photo.Faces {
			v, err := vectors.DecodeDim(f.Vector, grouping.Dim)
			if err != nil {
				return fmt.Errorf("%s: %w", photo.File, err)
			}
			photos[i] = append(photos[i], trial.Face{Pixels: f.Pixels, Score: f.Score, Vector: v})
			faces = append(faces, shown{photo.File, f.Picture})
		}
	}
	var levels []level
	for _, l := range trial.Run(photos) {
		levels = append(levels, show(l, faces))
	}
	out, err := os.Create(to)
	if err != nil {
		return err
	}
	defer out.Close()
	return page.Execute(out, levels)
}

func show(l trial.Level, faces []shown) level {
	pick := func(numbers []int) []shown {
		var picked []shown
		for _, n := range numbers {
			picked = append(picked, faces[n])
		}
		return picked
	}
	out := level{Join: fmt.Sprintf("%.2f", l.Join), Chosen: l.Chosen, Unusable: l.Unusable, Waiting: pick(l.Waiting)}
	for i, p := range l.People {
		out.Groups = append(out.Groups, group{i + 1, pick(p)})
		out.Grouped += len(p)
	}
	for _, q := range l.Questions {
		out.Questions = append(out.Questions, question{
			fmt.Sprintf("%.2f", q.Likeness), q.A + 1, q.B + 1,
			first(out.Groups[q.A].Faces, 4), first(out.Groups[q.B].Faces, 4),
		})
	}
	return out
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
