package main

import (
	"log"

	"nenapu/server/internal/app"
)

func main() {
	if err := app.New().Start(); err != nil {
		log.Fatal(err)
	}
}
