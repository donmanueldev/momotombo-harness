package jsonx

import (
	"errors"
	"testing"
)

func parse(t *testing.T, text string) *Object {
	t.Helper()
	object, err := ParseObject([]byte(text))
	if err != nil {
		t.Fatalf("%s: %v", text, err)
	}
	return object
}

func TestFormatKeepsOrderNumbersAndText(t *testing.T) {
	const text = `{
  "zeta": 1.50,
  "big": 12345678901234567890,
  "hooks": {
    "run": "a && b > c <é>",
    "empty": {},
    "none": []
  },
  "alpha": [
    null,
    true,
    {
      "b": 1,
      "a": 2
    }
  ]
}`
	if got := Format(parse(t, text), "  "); got != text {
		t.Errorf("got:\n%s", got)
	}
	if got, want := Format(parse(t, `{"b": [1, {"a": null}], "a": {}}`), ""), `{"b":[1,{"a":null}],"a":{}}`; got != want {
		t.Errorf("one line: got %s, want %s", got, want)
	}
}

func TestParseObjectRejects(t *testing.T) {
	for text, want := range map[string]error{
		"": ErrEmpty, " \n": ErrEmpty, "[]": ErrNotObject, `"x"`: ErrNotObject, "null": ErrNotObject, "{} {}": ErrNotObject,
	} {
		if _, err := ParseObject([]byte(text)); !errors.Is(err, want) {
			t.Errorf("%q: got %v, want %v", text, err, want)
		}
	}
	for _, text := range []string{"{", `{"a":1,}`, `{"a" 1}`, "[1,]", "{ // note", "{} x", `{"a":`} {
		if _, err := ParseObject([]byte(text)); err == nil || errors.Is(err, ErrEmpty) || errors.Is(err, ErrNotObject) {
			t.Errorf("%q: got %v, want a syntax error", text, err)
		}
	}
}

func TestEqual(t *testing.T) {
	for _, test := range []struct {
		a, b string
		want bool
	}{
		{`{"a":1,"b":[1,2]}`, `{"b":[1,2],"a":1}`, true},
		{`{"a":[1,2]}`, `{"a":[2,1]}`, false},
		{`{"a":null}`, `{}`, false},
		{`{"a":null}`, `{"b":null}`, false},
		{`{"a":{}}`, `{"a":[]}`, false},
		{`{"a":"1"}`, `{"a":1}`, false},
		{`{"a":1}`, `{"a":{}}`, false},
	} {
		if got := Equal(parse(t, test.a), parse(t, test.b)); got != test.want {
			t.Errorf("Equal(%s, %s) = %v", test.a, test.b, got)
		}
	}
	if Equal((*Object)(nil), parse(t, `{"a":1}`)) {
		t.Error("a missing object equals one with keys")
	}
}

func TestMerge(t *testing.T) {
	base, over := parse(t, `{"b":{"x":1,"y":[1]},"a":1}`), parse(t, `{"c":3,"b":{"y":[2],"z":null}}`)
	if got, want := Format(Merge(base, over), ""), `{"b":{"x":1,"y":[2],"z":null},"a":1,"c":3}`; got != want {
		t.Errorf("got %s, want %s", got, want)
	}
	if got := Format(base, ""); got != `{"b":{"x":1,"y":[1]},"a":1}` {
		t.Errorf("Merge changed its argument: %s", got)
	}
}

func TestDelete(t *testing.T) {
	object := parse(t, `{"a":1,"b":2,"c":3}`)
	object.Delete("b")
	object.Delete("missing")
	object.Set("a", nil)
	if got, want := Format(object, ""), `{"a":null,"c":3}`; got != want {
		t.Errorf("got %s, want %s", got, want)
	}
}
