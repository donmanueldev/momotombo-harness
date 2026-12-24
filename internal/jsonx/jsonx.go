// Package jsonx reads and writes JSON without reordering it. encoding/json sorts the keys of a
// map, which would rewrite a person's whole settings file to add one key.
package jsonx

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"os"
	"slices"
	"strings"
)

// Object is a JSON object that remembers the order of its keys. Values are *Object, []any,
// string, json.Number, bool, or nil.
type Object struct {
	keys   []string
	values map[string]any
}

func NewObject() *Object { return &Object{values: map[string]any{}} }

func (o *Object) Keys() []string { return slices.Clone(o.keys) }

// Len is 0 for a nil object too.
func (o *Object) Len() int {
	if o == nil {
		return 0
	}
	return len(o.keys)
}

func (o *Object) Get(key string) (any, bool) {
	v, ok := o.values[key]
	return v, ok
}

// Set keeps the position of a key that exists and appends a new one.
func (o *Object) Set(key string, value any) {
	if _, ok := o.values[key]; !ok {
		o.keys = append(o.keys, key)
	}
	o.values[key] = value
}

func (o *Object) Delete(key string) {
	if _, ok := o.values[key]; !ok {
		return
	}
	delete(o.values, key)
	o.keys = slices.DeleteFunc(o.keys, func(k string) bool { return k == key })
}

// Object returns the object stored under key, or nil.
func (o *Object) Object(key string) *Object {
	child, _ := o.values[key].(*Object)
	return child
}

// Array returns the array stored under key, or nil.
func (o *Object) Array(key string) []any {
	list, _ := o.values[key].([]any)
	return list
}

// String returns the string stored under key, or "".
func (o *Object) String(key string) string {
	s, _ := o.values[key].(string)
	return s
}

// Truthy reports whether key holds something other than null or false.
func (o *Object) Truthy(key string) bool {
	v, ok := o.values[key]
	return ok && v != nil && v != false
}

var (
	ErrEmpty     = errors.New("no JSON value")
	ErrNotObject = errors.New("not a JSON object")
)

// Parse reads exactly one JSON value. It returns ErrEmpty when there is none, and
// ErrNotObject when there are several.
func Parse(data []byte) (any, error) {
	dec := json.NewDecoder(bytes.NewReader(data))
	var document, second json.RawMessage
	if err := dec.Decode(&document); errors.Is(err, io.EOF) {
		return nil, ErrEmpty
	} else if err != nil {
		return nil, err
	}
	if err := dec.Decode(&second); err == nil {
		return nil, ErrNotObject
	} else if !errors.Is(err, io.EOF) {
		return nil, err
	}
	// Decode checked the syntax, which reading token by token does only in part.
	dec = json.NewDecoder(bytes.NewReader(document))
	dec.UseNumber()
	return read(dec)
}

// ParseObject reads one JSON object. It returns ErrNotObject for any other value.
func ParseObject(data []byte) (*Object, error) {
	value, err := Parse(data)
	if err != nil {
		return nil, err
	}
	obj, ok := value.(*Object)
	if !ok {
		return nil, ErrNotObject
	}
	return obj, nil
}

func ReadObject(path string) (*Object, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	return ParseObject(data)
}

func read(dec *json.Decoder) (any, error) {
	token, err := dec.Token()
	if err != nil {
		return nil, err
	}
	switch token {
	case json.Delim('{'):
		obj := NewObject()
		for dec.More() {
			key, err := dec.Token()
			if err != nil {
				return nil, err
			}
			value, err := read(dec)
			if err != nil {
				return nil, err
			}
			obj.Set(key.(string), value) // the decoder accepts only strings as keys
		}
		_, err := dec.Token()
		return obj, err
	case json.Delim('['):
		list := []any{}
		for dec.More() {
			value, err := read(dec)
			if err != nil {
				return nil, err
			}
			list = append(list, value)
		}
		_, err := dec.Token()
		return list, err
	}
	return token, nil
}

// Format writes a value with the given indentation ("" for one line). It ends without a newline.
func Format(value any, indent string) string {
	var b strings.Builder
	write(&b, value, indent, "")
	return b.String()
}

func write(b *strings.Builder, value any, indent, prefix string) {
	inner := prefix + indent
	open := func(delim string) {
		b.WriteString(delim)
		if indent != "" {
			b.WriteString("\n" + inner)
		}
	}
	next := func() {
		b.WriteString(",")
		if indent != "" {
			b.WriteString("\n" + inner)
		}
	}
	end := func(delim string) {
		if indent != "" {
			b.WriteString("\n" + prefix)
		}
		b.WriteString(delim)
	}
	switch v := value.(type) {
	case *Object:
		if v.Len() == 0 {
			b.WriteString("{}")
			return
		}
		open("{")
		for i, key := range v.keys {
			if i > 0 {
				next()
			}
			b.WriteString(scalar(key) + ":")
			if indent != "" {
				b.WriteString(" ")
			}
			write(b, v.values[key], indent, inner)
		}
		end("}")
	case []any:
		if len(v) == 0 {
			b.WriteString("[]")
			return
		}
		open("[")
		for i, item := range v {
			if i > 0 {
				next()
			}
			write(b, item, indent, inner)
		}
		end("]")
	default:
		b.WriteString(scalar(v))
	}
}

func scalar(value any) string {
	var b bytes.Buffer
	enc := json.NewEncoder(&b)
	enc.SetEscapeHTML(false) // "&&" in a command must stay readable
	if err := enc.Encode(value); err != nil {
		panic(err) // only strings, numbers, booleans, and null get here
	}
	return strings.TrimSuffix(b.String(), "\n")
}

// Equal compares two values. The order of keys doesn't count; the order of arrays does.
func Equal(a, b any) bool {
	switch x := a.(type) {
	case *Object:
		y, ok := b.(*Object)
		if !ok || x.Len() != y.Len() {
			return false
		}
		for _, key := range x.keys {
			other, ok := y.Get(key)
			if !ok || !Equal(x.values[key], other) {
				return false
			}
		}
		return true
	case []any:
		y, ok := b.([]any)
		return ok && slices.EqualFunc(x, y, Equal)
	}
	switch b.(type) {
	case *Object, []any:
		return false
	}
	return a == b
}

// Merge returns base with over on top: objects merge key by key, anything else is replaced.
// Neither argument changes.
func Merge(base, over *Object) *Object {
	merged := NewObject()
	for _, key := range base.keys {
		merged.Set(key, base.values[key])
	}
	for _, key := range over.keys {
		value := over.values[key]
		if a, b := base.Object(key), over.Object(key); a != nil && b != nil {
			value = Merge(a, b)
		}
		merged.Set(key, value)
	}
	return merged
}
