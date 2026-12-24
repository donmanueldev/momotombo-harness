// Command harness installs the Momotombo agent harness on this machine (global layer)
// and sets up product repositories (project layer). Run `harness help`.
package main

import (
	"os"

	"github.com/donmanueldev/momotombo-harness/internal/cli"
)

func main() {
	os.Exit(cli.Run(os.Args[1:]))
}
