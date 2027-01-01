module j2

import math
import strconv
import strings

pub enum UndefinedBehavior {
	lenient
	chainable
	semi_strict
	strict
}

pub enum ValueKind {
	undefined
	none
	bool_
	number
	string_
	bytes_
	seq
	map_
	iterable
	callable
	plain
	invalid
}

pub fn (kind ValueKind) str() string {
	return match kind {
		.undefined { 'undefined' }
		.none { 'none' }
		.bool_ { 'bool' }
		.number { 'number' }
		.string_ { 'string' }
		.bytes_ { 'bytes' }
		.seq { 'sequence' }
		.map_ { 'map' }
		.iterable { 'iterator' }
		.callable { 'callable' }
		.plain { 'plain object' }
		.invalid { 'invalid value' }
	}
}

pub struct Value {
pub mut:
	kind         ValueKind
	bool_value   bool
	int_value    i64
	float_value  f64
	is_float     bool
	big_value    string
	string_value string
	bytes_value  []u8
	seq_value    []Value
	map_value    map[string]Value
	obj          ?Object
	iter_name    string
	safe         bool
	tuple        bool
	silent       bool
}

// Value.undefined creates a missing value.
pub fn Value.undefined() Value {
	return Value{
		kind: .undefined
	}
}

// Value.silent_undefined does not trigger strict undefined errors when rendered or tested.
pub fn Value.silent_undefined() Value {
	return Value{
		kind:   .undefined
		silent: true
	}
}

// Value.from_none creates a `none` value.
pub fn Value.from_none() Value {
	return Value{
		kind: .none
	}
}

// Value.from_bool creates a boolean value.
pub fn Value.from_bool(v bool) Value {
	return Value{
		kind:       .bool_
		bool_value: v
	}
}

// Value.from_int creates an integer value.
pub fn Value.from_int(v i64) Value {
	return Value{
		kind:      .number
		int_value: v
	}
}

// Value.from_float creates a floating-point value.
pub fn Value.from_float(v f64) Value {
	return Value{
		kind:        .number
		float_value: v
		is_float:    true
	}
}

// Value.from_big_int creates an arbitrary precision integer from its decimal representation.
pub fn Value.from_big_int(decimal string) Value {
	return Value{
		kind:      .number
		big_value: decimal
	}
}

// Value.from_string creates a string value that is subject to auto-escaping.
pub fn Value.from_string(v string) Value {
	return Value{
		kind:         .string_
		string_value: v
	}
}

// Value.from_safe_string creates a string value that auto-escaping leaves unchanged.
pub fn Value.from_safe_string(v string) Value {
	return Value{
		kind:         .string_
		string_value: v
		safe:         true
	}
}

// Value.from_bytes creates a byte string value.
pub fn Value.from_bytes(v []u8) Value {
	return Value{
		kind:        .bytes_
		bytes_value: v
	}
}

// Value.from_seq creates a list value.
pub fn Value.from_seq(v []Value) Value {
	return Value{
		kind:      .seq
		seq_value: v
	}
}

// Value.from_tuple creates a tuple value.
pub fn Value.from_tuple(v []Value) Value {
	return Value{
		kind:      .seq
		seq_value: v
		tuple:     true
	}
}

// Value.from_map creates a dictionary value from a copy of the map.
pub fn Value.from_map(v map[string]Value) Value {
	return Value{
		kind:      .map_
		map_value: v.clone()
	}
}

// Value.from_iterator creates a sized lazy iterator value such as the result of `range`.
pub fn Value.from_iterator(name string, items []Value) Value {
	return Value{
		kind:      .iterable
		seq_value: items
		iter_name: name
	}
}

// Value.from_object wraps an object; the value kind follows its `object_repr` and `is_callable`.
pub fn Value.from_object(object Object) Value {
	kind := if object.is_callable() {
		ValueKind.callable
	} else {
		match object.object_repr() {
			.plain { ValueKind.plain }
			.map_ { ValueKind.map_ }
			.seq { ValueKind.seq }
			.iterable { ValueKind.iterable }
		}
	}
	return Value{
		kind: kind
		obj:  object
	}
}

// Value.from_callable wraps a callable object; it is equivalent to `Value.from_object`.
pub fn Value.from_callable(object Object) Value {
	return Value.from_object(object)
}

pub fn (v Value) is_undefined() bool {
	return v.kind == .undefined
}

pub fn (v Value) is_silent_undefined() bool {
	return v.kind == .undefined && v.silent
}

pub fn (v Value) is_none() bool {
	return v.kind == .none
}

pub fn (v Value) is_safe() bool {
	return v.kind == .string_ && v.safe
}

pub fn (v Value) is_tuple() bool {
	return v.kind == .seq && v.tuple && v.obj == none
}

pub fn (v Value) is_big_int() bool {
	return v.kind == .number && v.big_value.len > 0
}

// is_actual_int reports whether the value is stored as a machine integer.
pub fn (v Value) is_actual_int() bool {
	return v.kind == .number && !v.is_float && v.big_value.len == 0
}

pub fn (v Value) is_actual_float() bool {
	return v.kind == .number && v.is_float
}

pub fn (v Value) is_iterator() bool {
	return v.kind == .iterable && v.obj == none
}

pub fn (v Value) is_callable() bool {
	if o := v.obj {
		return o.is_callable()
	}
	return false
}

pub fn (v Value) is_true() bool {
	if o := v.obj {
		return value_object_truth(o)
	}
	return match v.kind {
		.undefined, .none, .invalid { false }
		.bool_ { v.bool_value }
		.number {
			if v.big_value.len > 0 {
				v.big_value != '0'
			} else if v.is_float {
				v.float_value != 0.0 && !math.is_nan(v.float_value)
			} else {
				v.int_value != 0
			}
		}
		.string_ { v.string_value.len > 0 }
		.bytes_ { v.bytes_value.len > 0 }
		.seq, .iterable { v.seq_value.len > 0 }
		.map_ { v.map_value.len > 0 }
		.callable, .plain { true }
	}
}

pub fn (v Value) as_string() ?string {
	if v.kind == .string_ && v.obj == none {
		return v.string_value
	}
	return none
}

// as_int returns integers and integral floats.
pub fn (v Value) as_int() ?i64 {
	if v.kind != .number || v.big_value.len > 0 {
		return none
	}
	if v.is_float {
		if v.float_value == math.trunc(v.float_value) && !math.is_inf(v.float_value, 0) {
			return i64(v.float_value)
		}
		return none
	}
	return v.int_value
}

pub fn (v Value) as_float() ?f64 {
	if v.kind != .number || v.big_value.len > 0 {
		return none
	}
	return if v.is_float { v.float_value } else { f64(v.int_value) }
}

pub fn (v Value) as_bool() ?bool {
	if v.kind == .bool_ {
		return v.bool_value
	}
	return none
}

// as_slice returns the items of lists and tuples.
pub fn (v Value) as_slice() ?[]Value {
	if v.kind == .seq && v.obj == none {
		return v.seq_value
	}
	return none
}

pub fn (v Value) as_map() ?map[string]Value {
	if o := v.obj {
		return o.to_map()
	}
	if v.kind == .map_ {
		return v.map_value
	}
	return none
}

pub fn (v Value) as_object() ?Object {
	return v.obj
}

pub fn (v Value) len() ?int {
	if o := v.obj {
		n := value_object_len(o)
		if n >= 0 {
			return n
		}
		return none
	}
	return match v.kind {
		.string_ { v.string_value.runes().len }
		.bytes_ { v.bytes_value.len }
		.seq, .iterable { v.seq_value.len }
		.map_ { v.map_value.len }
		else { none }
	}
}

fn value_sequence_index(length int, key Value) ?int {
	mut idx := key.as_int()?
	if idx < 0 {
		idx += length
	}
	if idx >= 0 && idx < length {
		return int(idx)
	}
	return none
}

pub fn (v Value) get_item(key Value) Value {
	if o := v.obj {
		if item := o.get_item(key) {
			return item
		}
		if name := key.as_string() {
			return o.get_attr(name)
		}
		return Value.undefined()
	}
	match v.kind {
		.seq, .iterable {
			if idx := value_sequence_index(v.seq_value.len, key) {
				return v.seq_value[idx]
			}
		}
		.map_ {
			if name := key.as_string() {
				if item := v.map_value[name] {
					return item
				}
			}
		}
		.string_ {
			runes := v.string_value.runes()
			if idx := value_sequence_index(runes.len, key) {
				return Value.from_string(runes[idx].str())
			}
		}
		else {}
	}
	return Value.undefined()
}

pub fn (v Value) get_attr(name string) Value {
	if o := v.obj {
		return o.get_attr(name)
	}
	if v.kind == .map_ {
		if item := v.map_value[name] {
			return item
		}
	}
	return Value.undefined()
}

// value_sorted_keys returns the keys of a map in lexical order.
pub fn value_sorted_keys(m map[string]Value) []string {
	mut keys := m.keys()
	keys.sort()
	return keys
}

// iter returns the items produced by iterating the value or none when it is not iterable.
pub fn (v Value) iter() ?[]Value {
	if o := v.obj {
		return value_iterate_object(o)
	}
	return match v.kind {
		.seq, .iterable {
			v.seq_value
		}
		.map_ {
			value_sorted_keys(v.map_value).map(Value.from_string(it))
		}
		.string_ {
			v.string_value.runes().map(Value.from_string(it.str()))
		}
		else {
			none
		}
	}
}

pub fn (v Value) clone() Value {
	mut result := v
	result.seq_value = v.seq_value.clone()
	result.map_value = v.map_value.clone()
	return result
}

pub fn (v Value) str() string {
	if o := v.obj {
		return o.to_str()
	}
	return match v.kind {
		.undefined { '' }
		.none { 'None' }
		.bool_ { value_python_bool(v.bool_value) }
		.number { value_format_number(v) }
		.string_ { v.string_value }
		.bytes_ { v.bytes_value.bytestr() }
		.seq { value_format_sequence(v.seq_value, v.tuple) }
		.iterable { '[' + v.seq_value.map(it.repr()).join(', ') + ']' }
		.map_ { value_format_map(v.map_value, false) }
		.callable, .plain { '<object>' }
		.invalid { '<invalid>' }
	}
}

pub fn (v Value) repr() string {
	if o := v.obj {
		return o.to_str()
	}
	return match v.kind {
		.undefined { 'undefined' }
		.none { 'None' }
		.bool_ { value_python_bool(v.bool_value) }
		.number { value_format_number(v) }
		.string_ { value_python_string_repr(v.string_value) }
		.bytes_ { 'b' + value_go_quote_bytes(v.bytes_value) }
		.seq { value_format_sequence(v.seq_value, v.tuple) }
		.iterable { '<iterator>' }
		.map_ { value_format_map(v.map_value, true) }
		.callable, .plain { '<object>' }
		.invalid { '<invalid>' }
	}
}

fn value_python_bool(b bool) string {
	return if b { 'True' } else { 'False' }
}

fn value_format_number(v Value) string {
	if v.big_value.len > 0 {
		return v.big_value
	}
	if v.is_float {
		return value_format_float(v.float_value)
	}
	return v.int_value.str()
}

// value_format_float mirrors the Python-like float display used by the engine.
pub fn value_format_float(d f64) string {
	if math.is_inf(d, 1) {
		return 'inf'
	}
	if math.is_inf(d, -1) {
		return '-inf'
	}
	if math.is_nan(d) {
		return 'nan'
	}
	if d == math.trunc(d) && math.abs(d) < 1e15 {
		if d == 0 && math.signbit(d) {
			return '-0.0'
		}
		return i64(d).str() + '.0'
	}
	return value_format_float_g(d)
}

// value_format_float_g formats like Go's %g with the shortest representation.
pub fn value_format_float_g(d f64) string {
	return value_format_float_g_threshold(d, 6)
}

fn value_format_sequence(items []Value, tuple bool) string {
	parts := items.map(it.repr())
	if tuple {
		suffix := if items.len == 1 { ',' } else { '' }
		return '(' + parts.join(', ') + suffix + ')'
	}
	return '[' + parts.join(', ') + ']'
}

fn value_format_map(m map[string]Value, numeric_keys bool) string {
	mut parts := []string{}
	for k in value_sorted_keys(m) {
		key := if numeric_keys { value_format_map_key(k) } else { value_python_string_repr(k) }
		parts << '${key}: ${m[k].repr()}'
	}
	return '{' + parts.join(', ') + '}'
}

fn value_format_map_key(key string) string {
	if key.len > 0 && (key[0] == `-` || key[0].is_digit()) {
		i := strconv.parse_int(key, 10, 64) or { return value_python_string_repr(key) }
		if i.str() == key {
			return key
		}
	}
	return value_python_string_repr(key)
}

// value_python_string_repr quotes a string the way Python's repr() does.
pub fn value_python_string_repr(s string) string {
	quote := if s.contains("'") && !s.contains('"') { `"` } else { `'` }
	mut b := strings.new_builder(s.len + 2)
	b.write_rune(quote)
	for ch in s.runes() {
		match ch {
			`'` {
				if quote == `'` {
					b.write_string("\\'")
				} else {
					b.write_rune(ch)
				}
			}
			`"` {
				if quote == `"` {
					b.write_string('\\"')
				} else {
					b.write_rune(ch)
				}
			}
			`\\` {
				b.write_string('\\\\')
			}
			`\n` {
				b.write_string('\\n')
			}
			`\r` {
				b.write_string('\\r')
			}
			`\t` {
				b.write_string('\\t')
			}
			else {
				if ch < 0x20 || ch == 0x7f || (ch >= 0x80 && ch <= 0x9f) {
					b.write_string('\\x${u32(ch):02x}')
				} else {
					b.write_rune(ch)
				}
			}
		}
	}
	b.write_rune(quote)
	return b.str()
}

fn value_go_quote_bytes(data []u8) string {
	mut b := strings.new_builder(data.len + 2)
	b.write_u8(`"`)
	for c in data {
		match c {
			`"` { b.write_string('\\"') }
			`\\` { b.write_string('\\\\') }
			`\n` { b.write_string('\\n') }
			`\r` { b.write_string('\\r') }
			`\t` { b.write_string('\\t') }
			else {
				if c < 0x20 || c >= 0x7f {
					b.write_string('\\x${c:02x}')
				} else {
					b.write_u8(c)
				}
			}
		}
	}
	b.write_u8(`"`)
	return b.str()
}

// same_as checks identity for containers and objects and strict equality for primitives.
pub fn (v Value) same_as(other Value) bool {
	if o1 := v.obj {
		if o2 := other.obj {
			return value_object_ptr(o1) == value_object_ptr(o2)
		}
		return false
	}
	if other.obj != none {
		return false
	}
	if v.kind == .seq || v.kind == .map_ {
		if v.kind != other.kind || v.tuple != other.tuple {
			return false
		}
		if v.kind == .seq {
			return v.seq_value.len == other.seq_value.len && v.seq_value.data == other.seq_value.data
		}
		return false
	}
	if v.kind != other.kind || v.is_actual_int() != other.is_actual_int() {
		return false
	}
	return v.equal(other)
}

fn value_object_ptr(o Object) voidptr {
	return o.object_id()
}
