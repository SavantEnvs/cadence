// Package harness holds the go-fuzz style fuzz entry points for the Mayhem integration.
// Each function is built into its own libFuzzer binary with `go-fuzz-build -libfuzzer -func`.
package harness

import (
	"github.com/onflow/cadence/common"
	"github.com/onflow/cadence/encoding/ccf"
	"github.com/onflow/cadence/encoding/json"
	"github.com/onflow/cadence/formatter"
	"github.com/onflow/cadence/parser"
	"github.com/onflow/cadence/sema"
	"github.com/onflow/cadence/stdlib"
	. "github.com/onflow/cadence/test_utils/common_utils"
)

// FuzzParse: lexer + full program parser.
func FuzzParse(data []byte) int {
	program, err := parser.ParseProgram(nil, data, parser.Config{})
	if err != nil || program == nil {
		return 0
	}
	return 1
}

// FuzzCheck: parser followed by the semantic checker (upstream's root fuzz.go).
func FuzzCheck(data []byte) int {
	program, err := parser.ParseProgram(nil, data, parser.Config{})
	if err != nil {
		return 0
	}
	checker, err := sema.NewChecker(
		program,
		TestLocation,
		nil,
		&sema.Config{
			AccessCheckMode: sema.AccessCheckModeNotSpecifiedUnrestricted,
		},
	)
	if err != nil {
		return 0
	}
	if err = checker.Check(); err != nil {
		return 0
	}
	return 1
}

// FuzzParseEntry: the standalone parser entry points, selected by the first byte
// (type IDs, transaction argument lists, expressions, statements, declarations).
func FuzzParseEntry(data []byte) int {
	if len(data) == 0 {
		return -1
	}
	selector, input := data[0], data[1:]
	var errs []error
	switch selector % 5 {
	case 0:
		_, errs = parser.ParseType(nil, input, parser.Config{})
	case 1:
		_, errs = parser.ParseExpression(nil, input, parser.Config{})
	case 2:
		_, errs = parser.ParseStatements(nil, input, parser.Config{})
	case 3:
		_, errs = parser.ParseDeclarations(nil, input, parser.Config{})
	case 4:
		_, errs = parser.ParseArgumentList(nil, input, parser.Config{})
	}
	if len(errs) > 0 {
		return 0
	}
	return 1
}

// FuzzFormat: the formatter, which parses, prints and re-parses to verify.
func FuzzFormat(data []byte) int {
	if _, err := formatter.Format(data, formatter.Default()); err != nil {
		return 0
	}
	return 1
}

// FuzzCCFDecode: CCF decoder; a decoded value is re-encoded to reach the encoder too.
func FuzzCCFDecode(data []byte) int {
	value, err := ccf.Decode(nil, data)
	if err != nil {
		return 0
	}
	_, _ = ccf.Encode(value)
	return 1
}

// FuzzJSONDecode: JSON-Cadence decoder (transaction arguments, events).
func FuzzJSONDecode(data []byte) int {
	if _, err := json.Decode(nil, data); err != nil {
		return 0
	}
	return 1
}

// FuzzTypeID: location and type-ID string parsing.
func FuzzTypeID(data []byte) int {
	s := string(data)
	_, _, err1 := common.DecodeTypeID(nil, s)
	_, _, err2 := stdlib.DecodeFlowLocationTypeID(s)
	if err1 != nil && err2 != nil {
		return 0
	}
	return 1
}
