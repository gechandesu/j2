module j2

import math
import strconv
import strings
import encoding.utf8

fn format_for_safe_output(mut state State, val Value, force_escape bool) !string {
	if val.is_safe() {
		return val.str()
	}
	if force_escape {
		return state.format_escaped(val)
	}
	return state.format(val)
}

fn preserve_safety(input Value, output string) Value {
	if input.is_safe() {
		return Value.from_safe_string(output)
	}
	return Value.from_string(output)
}

// html_escape escapes a string for safe use in HTML.
pub fn html_escape(s string) string {
	mut b := strings.new_builder(s.len + 8)
	for i := 0; i < s.len; i++ {
		c := s[i]
		match c {
			`<` { b.write_string('&lt;') }
			`>` { b.write_string('&gt;') }
			`&` { b.write_string('&amp;') }
			`"` { b.write_string('&quot;') }
			`'` { b.write_string('&#x27;') }
			`/` { b.write_string('&#x2f;') }
			else { b.write_u8(c) }
		}
	}
	return b.str()
}

fn is_unicode_space(r rune) bool {
	return match r {
		` `, `\t`, `\n`, `\v`, `\f`, `\r`, 0x85, 0xa0 { true }
		else { r > 0x7f && utf8.is_space(r) }
	}
}

fn rune_upper(r rune) string {
	return utf8.to_upper(r.str())
}

fn rune_lower(r rune) string {
	return utf8.to_lower(r.str())
}

fn rune_is_upper(r rune) bool {
	s := r.str()
	return utf8.to_lower(s) != s && utf8.to_upper(s) == s
}

fn rune_is_lower(r rune) bool {
	s := r.str()
	return utf8.to_upper(s) != s && utf8.to_lower(s) == s
}

fn str_lower(s string) string {
	return utf8.to_lower(s)
}

fn str_compare(a string, b string) int {
	if a < b {
		return -1
	}
	if a > b {
		return 1
	}
	return 0
}

// stable_sort is a merge sort; `less` reports whether a sorts before b.
fn stable_sort(mut items []Value, less fn (a Value, b Value) bool) {
	if items.len < 2 {
		return
	}
	mut buf := []Value{len: items.len}
	merge_sort_range(mut items, mut buf, 0, items.len, less)
}

fn merge_sort_range(mut items []Value, mut buf []Value, lo int, hi int, less fn (a Value, b Value) bool) {
	if hi - lo < 2 {
		return
	}
	mid := (lo + hi) / 2
	merge_sort_range(mut items, mut buf, lo, mid, less)
	merge_sort_range(mut items, mut buf, mid, hi, less)
	mut i := lo
	mut j := mid
	mut k := lo
	for i < mid && j < hi {
		if less(items[j], items[i]) {
			buf[k] = items[j]
			j++
		} else {
			buf[k] = items[i]
			i++
		}
		k++
	}
	for i < mid {
		buf[k] = items[i]
		i++
		k++
	}
	for j < hi {
		buf[k] = items[j]
		j++
		k++
	}
	for x in lo .. hi {
		items[x] = buf[x]
	}
}

fn sort_strings_by(mut keys []string, less fn (a string, b string) bool) {
	mut vals := keys.map(Value.from_string(it))
	stable_sort(mut vals, fn [less] (a Value, b Value) bool {
		return less(a.string_value, b.string_value)
	})
	for i, v in vals {
		keys[i] = v.string_value
	}
}

fn filter_upper(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if s := val.as_string() {
		return preserve_safety(val, utf8.to_upper(s))
	}
	return val
}

fn filter_lower(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if s := val.as_string() {
		return preserve_safety(val, utf8.to_lower(s))
	}
	return val
}

fn filter_capitalize(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if s := val.as_string() {
		runes := s.runes()
		if runes.len == 0 {
			return val
		}
		output := rune_upper(runes[0]) + utf8.to_lower(runes[1..].string())
		return preserve_safety(val, output)
	}
	return val
}

fn filter_title(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if s := val.as_string() {
		mut b := strings.new_builder(s.len)
		mut capitalize_next := true
		for r in s.runes() {
			if is_unicode_space(r) || r in [`-`, `(`, `{`, `[`, `<`] {
				capitalize_next = true
				b.write_rune(r)
			} else if capitalize_next {
				b.write_string(rune_upper(r))
				capitalize_next = false
			} else {
				b.write_string(rune_lower(r))
			}
		}
		return Value.from_string(b.str())
	}
	return val
}

fn filter_trim(mut _ State, val Value, args []Value, _ map[string]Value) !Value {
	if s := val.as_string() {
		mut chars := ' \t\n\r'
		if args.len > 0 {
			if c := args[0].as_string() {
				chars = c
			}
		}
		return preserve_safety(val, trim_runes(s, chars))
	}
	return val
}

fn trim_runes(s string, chars string) string {
	cut := chars.runes()
	mut runes := s.runes()
	mut start := 0
	mut end := runes.len
	for start < end && runes[start] in cut {
		start++
	}
	for end > start && runes[end - 1] in cut {
		end--
	}
	return runes[start..end].string()
}

// replace_n replaces up to n occurrences (all when n < 0), like Go's strings.Replace.
fn replace_n(s string, old string, new string, n int) string {
	if n == 0 || old == new {
		return s
	}
	if old.len == 0 {
		runes := s.runes()
		mut b := strings.new_builder(s.len + new.len * (runes.len + 1))
		mut count := 0
		for r in runes {
			if n < 0 || count < n {
				b.write_string(new)
				count++
			}
			b.write_rune(r)
		}
		if n < 0 || count < n {
			b.write_string(new)
		}
		return b.str()
	}
	if n < 0 {
		return s.replace(old, new)
	}
	mut b := strings.new_builder(s.len)
	mut start := 0
	mut count := 0
	for count < n {
		idx := s.index_after(old, start) or { break }
		b.write_string(s[start..idx])
		b.write_string(new)
		start = idx + old.len
		count++
	}
	b.write_string(s[start..])
	return b.str()
}

fn filter_replace(mut state State, val Value, args []Value, _ map[string]Value) !Value {
	if s0 := val.as_string() {
		mut s := s0
		if args.len < 2 {
			return error('replace requires old and new arguments')
		}
		old := args[0].as_string() or { '' }
		mut new := args[1].as_string() or { '' }
		mut count := -1
		if args.len > 2 {
			if c := args[2].as_int() {
				count = int(c)
			}
		}
		safety_aware := state.auto_escape_enabled()
			&& (val.is_safe() || args[0].is_safe() || args[1].is_safe())
		if safety_aware {
			s = format_for_safe_output(mut state, val, false)!
			new = format_for_safe_output(mut state, args[1], false)!
			return Value.from_safe_string(replace_n(s, old, new, count))
		}
		return Value.from_string(replace_n(s, old, new, count))
	}
	return val
}

fn filter_format(mut state State, val Value, args []Value, kwargs map[string]Value) !Value {
	format_str := val.as_string() or {
		return err_new(.invalid_operation, 'format filter expects a string')
	}
	mut all_args := args.clone()
	if kwargs.len > 0 {
		all_args << Value.from_map(kwargs)
	}
	strict := state.is_strict_or_semi_strict()
	is_safe := val.is_safe()
	mut prepared := []Value{}
	_ = prepared
	formatted := format_printf_with(format_str, all_args, fn [mut state, strict, is_safe] (arg Value, verb u8) !Value {
		if strict && arg.is_undefined() && !arg.is_silent_undefined() {
			return err_new(.undefined_var, 'undefined value')
		}
		if is_safe {
			if verb == `c` {
				return err_new(.invalid_operation, 'character formatting is not supported for safe format strings')
			}
			if arg.is_safe() || arg.kind == .bool_ || arg.kind == .number {
				return arg
			}
			escaped := format_for_safe_output(mut state, arg, true)!
			return Value.from_string(escaped)
		}
		return arg
	})!
	if is_safe {
		return Value.from_safe_string(formatted)
	}
	return Value.from_string(formatted)
}

type FormatTransform = fn (arg Value, verb u8) !Value

fn format_printf_with(format_str string, args []Value, transform FormatTransform) !string {
	mut out := strings.new_builder(format_str.len)
	mut arg_index := 0
	mut i := 0
	for i < format_str.len {
		if format_str[i] != `%` {
			out.write_u8(format_str[i])
			i++
			continue
		}
		if i + 1 < format_str.len && format_str[i + 1] == `%` {
			out.write_u8(`%`)
			i += 2
			continue
		}
		location := i
		i++
		mut key := ''
		if i < format_str.len && format_str[i] == `(` {
			end := format_str[i + 1..].index(')') or {
				return err_new(.invalid_operation, 'incomplete format key')
			}
			key = format_str[i + 1..i + 1 + end]
			i += end + 2
		}
		flags_start := i
		for i < format_str.len && '#0- +'.contains_u8(format_str[i]) {
			i++
		}
		flags := format_str[flags_start..i]
		width_start := i
		for i < format_str.len && format_str[i].is_digit() {
			i++
		}
		width := format_str[width_start..i]
		mut precision := ''
		mut has_precision := false
		if i < format_str.len && format_str[i] == `.` {
			i++
			has_precision = true
			prec_start := i
			for i < format_str.len && format_str[i].is_digit() {
				i++
			}
			precision = format_str[prec_start..i]
		}
		if i < format_str.len && format_str[i] in [`h`, `l`, `L`] {
			i++
		}
		if i >= format_str.len {
			return err_new(.invalid_operation, 'incomplete format specifier')
		}
		verb := format_str[i]
		i++
		if !'cdiouxXeEfFgGs'.contains_u8(verb) {
			return err_new(.invalid_operation, "invalid format verb '${rune(verb)}'")
		}
		mut arg := Value.undefined()
		if key.len > 0 {
			if args.len == 0 {
				return err_new(.invalid_operation, 'missing an argument for format spec at offset ${location}')
			}
			mapping := args[0].as_map() or {
				return err_new(.invalid_operation, 'format argument must be a mapping')
			}
			mapped := mapping[key] or {
				return err_new(.invalid_operation, 'missing an argument for format spec at offset ${location}')
			}
			if mapped.is_undefined() {
				return err_new(.invalid_operation, 'missing an argument for format spec at offset ${location}')
			}
			arg = mapped
		} else {
			if arg_index >= args.len {
				return err_new(.invalid_operation, 'missing an argument for format spec at offset ${location}')
			}
			arg = args[arg_index]
			arg_index++
		}
		if !isnil(transform) {
			arg = transform(arg, verb)!
		}
		spec := PrintfSpec{
			flags:         flags
			width:         if width.len > 0 { width.int() } else { 0 }
			precision:     if precision.len > 0 { precision.int() } else { 0 }
			has_precision: has_precision
		}
		out.write_string(format_printf_value(arg, spec, verb, location)!)
	}
	return out.str()
}

struct PrintfSpec {
	flags         string
	width         int
	precision     int
	has_precision bool
}

fn (spec PrintfSpec) pad(s string, numeric bool) string {
	n := s.runes().len
	if n >= spec.width {
		return s
	}
	fill := spec.width - n
	if spec.flags.contains('-') {
		return s + ' '.repeat(fill)
	}
	if spec.flags.contains('0') {
		if numeric && s.len > 0 && s[0] in [`-`, `+`, ` `] {
			return s[..1] + '0'.repeat(fill) + s[1..]
		}
		return '0'.repeat(fill) + s
	}
	return ' '.repeat(fill) + s
}

fn (spec PrintfSpec) sign(negative bool) string {
	if negative {
		return '-'
	}
	if spec.flags.contains('+') {
		return '+'
	}
	if spec.flags.contains(' ') {
		return ' '
	}
	return ''
}

fn format_printf_int(i i64, spec PrintfSpec, verb u8) string {
	negative := i < 0
	mag := if negative { u64(-(i + 1)) + 1 } else { u64(i) }
	mut digits := match verb {
		`o` { u64_to_base(mag, 8) }
		`x` { u64_to_base(mag, 16) }
		`X` { u64_to_base(mag, 16).to_upper() }
		else { mag.str() }
	}
	if spec.has_precision && digits.len < spec.precision {
		digits = '0'.repeat(spec.precision - digits.len) + digits
	}
	if spec.flags.contains('#') {
		match verb {
			`o` {
				if !digits.starts_with('0') {
					digits = '0' + digits
				}
			}
			`x` {
				digits = '0x' + digits
			}
			`X` {
				digits = '0X' + digits
			}
			else {}
		}
	}
	return spec.pad(spec.sign(negative) + digits, true)
}

fn u64_to_base(n u64, base u64) string {
	if n == 0 {
		return '0'
	}
	digits := '0123456789abcdef'
	mut out := []u8{}
	mut x := n
	for x > 0 {
		out << digits[int(x % base)]
		x /= base
	}
	return out.reverse().bytestr()
}

fn format_printf_float(f f64, spec PrintfSpec, verb u8) string {
	if math.is_nan(f) {
		return spec.pad('NaN', false)
	}
	if math.is_inf(f, 0) {
		return spec.pad(spec.sign(f < 0) + 'Inf', false)
	}
	negative := math.signbit(f)
	a := math.abs(f)
	mut body := ''
	lower := u8(verb | 0x20)
	if lower == `g` && !spec.has_precision {
		body = value_format_float_g(a)
		if verb == `G` {
			body = body.to_upper()
		}
	} else {
		prec := if spec.has_precision { spec.precision } else { 6 }
		mut cfmt := '%'
		if spec.flags.contains('#') {
			cfmt += '#'
		}
		cfmt += '.${prec}' + rune(verb).str()
		body = c_format_float(cfmt, a)
	}
	return spec.pad(spec.sign(negative) + body, true)
}

fn c_format_float(cfmt string, f f64) string {
	mut buf := []u8{len: 1200}
	n := unsafe { C.snprintf(&char(buf.data), uint(buf.len), &char(cfmt.str), f) }
	if n < 0 {
		return ''
	}
	if n >= buf.len {
		buf = []u8{len: n + 1}
		unsafe { C.snprintf(&char(buf.data), uint(buf.len), &char(cfmt.str), f) }
	}
	return buf[..n].bytestr()
}

fn format_printf_value(val Value, spec PrintfSpec, verb u8, location int) !string {
	match verb {
		`s` {
			mut s := val.str()
			if spec.has_precision {
				runes := s.runes()
				if runes.len > spec.precision {
					s = runes[..spec.precision].string()
				}
			}
			return spec.pad(s, false)
		}
		`c` {
			mut ch := rune(0)
			if val.is_actual_int() {
				i := val.as_int() or { 0 }
				if i < 0 || i > 0x10ffff || (i >= 0xd800 && i <= 0xdfff) {
					return err_new(.invalid_operation, "character format ('c') arg not in range(0x110000)")
				}
				ch = rune(i)
			} else if val.kind == .bool_ {
				if val.bool_value {
					ch = 1
				}
			} else if val.kind == .string_ {
				runes := (val.as_string() or { '' }).runes()
				if runes.len != 1 {
					return err_new(.invalid_operation, "character format ('c') requires integer or char")
				}
				ch = runes[0]
			} else {
				return err_new(.invalid_operation, "character format ('c') requires integer or char")
			}
			char_str := ch.str()
			padding := ' '.repeat(math.max(0, spec.width - 1))
			if spec.flags.contains('-') {
				return char_str + padding
			}
			return padding + char_str
		}
		`d`, `i`, `o`, `x`, `X` {
			if i := val.as_int() {
				return format_printf_int(i, spec, verb)
			}
			if val.kind == .bool_ {
				return format_printf_int(if val.bool_value { 1 } else { 0 }, spec, verb)
			}
			return err_new(.invalid_operation, 'invalid format spec at offset ${location}')
		}
		`e`, `E`, `f`, `F`, `g`, `G` {
			if f := val.as_float() {
				return format_printf_float(f, spec, verb)
			}
			return err_new(.invalid_operation, 'invalid format spec at offset ${location}')
		}
		else {
			return err_new(.invalid_operation, 'invalid format spec at offset ${location}')
		}
	}
}

fn filter_default(mut _ State, val Value, args []Value, kwargs map[string]Value) !Value {
	if kwargs.len > 0 {
		return err_new(.too_many_arguments, 'too many keyword arguments')
	}
	if val.is_undefined() {
		if args.len > 0 {
			return args[0]
		}
		return Value.from_string('')
	}
	mut check_bool := false
	if args.len > 1 {
		if b := args[1].as_bool() {
			check_bool = b
		}
	}
	if check_bool && !val.is_true() {
		if args.len > 0 {
			return args[0]
		}
		return Value.from_string('')
	}
	return val
}

fn filter_safe(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if s := val.as_string() {
		return Value.from_safe_string(s)
	}
	return Value.from_safe_string(val.str())
}

fn filter_escape(mut state State, val Value, _ []Value, _ map[string]Value) !Value {
	if val.is_safe() {
		return val
	}
	escaped := format_for_safe_output(mut state, val, true)!
	return Value.from_safe_string(escaped)
}

fn filter_string(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if val.kind == .string_ {
		return val
	}
	return Value.from_string(val.str())
}

fn filter_bool(mut state State, val Value, _ []Value, _ map[string]Value) !Value {
	if val.is_undefined() && state.undefined_behavior == .strict && !val.is_silent_undefined() {
		return err_new(.undefined_var, 'undefined value')
	}
	return Value.from_bool(val.is_true())
}

fn string_or_bytes(val Value) ?string {
	if s := val.as_string() {
		return s
	}
	if val.kind == .bytes_ {
		return val.bytes_value.bytestr()
	}
	return none
}

fn split_fields(s string) []string {
	mut result := []string{}
	mut current := []rune{}
	for r in s.runes() {
		if is_unicode_space(r) {
			if current.len > 0 {
				result << current.string()
				current.clear()
			}
		} else {
			current << r
		}
	}
	if current.len > 0 {
		result << current.string()
	}
	return result
}

fn split_whitespace_n(s string, n int) []string {
	mut result := []string{}
	runes := s.runes()
	mut start := -1
	for i, r in runes {
		if is_unicode_space(r) {
			if start >= 0 {
				result << runes[start..i].string()
				start = -1
				if result.len >= n - 1 {
					for j in i .. runes.len {
						if !is_unicode_space(runes[j]) {
							result << runes[j..].string()
							return result
						}
					}
					return result
				}
			}
		} else if start < 0 {
			start = i
		}
	}
	if start >= 0 {
		result << runes[start..].string()
	}
	return result
}

// split_n mirrors Go's strings.SplitN (n < 0 means no limit).
fn split_n(s string, sep string, n int) []string {
	if n == 0 {
		return []string{}
	}
	if sep.len == 0 {
		runes := s.runes()
		mut result := []string{}
		for i, r in runes {
			if n > 0 && result.len == n - 1 {
				result << runes[i..].string()
				return result
			}
			result << r.str()
		}
		return result
	}
	mut result := []string{}
	mut start := 0
	for n < 0 || result.len < n - 1 {
		idx := s.index_after(sep, start) or { break }
		result << s[start..idx]
		start = idx + sep.len
	}
	result << s[start..]
	return result
}

fn filter_split(mut _ State, val Value, args []Value, _ map[string]Value) !Value {
	s := string_or_bytes(val) or { return Value.from_seq([]Value{}) }
	mut split_on := ?string(none)
	if args.len > 0 && !args[0].is_none() {
		if sp := args[0].as_string() {
			split_on = sp
		}
	}
	mut max_splits := -1
	if args.len > 1 {
		if m := args[1].as_int() {
			max_splits = int(m) + 1
		}
	}
	mut parts := []string{}
	if sep := split_on {
		parts = if max_splits <= 0 { split_n(s, sep, -1) } else { split_n(s, sep, max_splits) }
	} else {
		parts = if max_splits <= 0 { split_fields(s) } else { split_whitespace_n(s, max_splits) }
	}
	return Value.from_seq(parts.map(preserve_safety(val, it)))
}

fn filter_lines(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	s := string_or_bytes(val) or { return Value.from_seq([]Value{}) }
	mut lines := []string{}
	if s.len > 0 {
		lines = s.split('\n')
		if s.ends_with('\n') {
			lines = lines[..lines.len - 1].clone()
		}
		for i in 0 .. lines.len - 1 {
			lines[i] = lines[i].trim_string_right('\r')
		}
		if s.ends_with('\r\n') && lines.len > 0 {
			lines[lines.len - 1] = lines[lines.len - 1].trim_string_right('\r')
		}
	}
	return Value.from_seq(lines.map(preserve_safety(val, it)))
}

fn filter_length(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if l := val.len() {
		return Value.from_int(l)
	}
	return Value.from_int(0)
}

fn iter_or_empty(val Value) []Value {
	return val.iter() or { []Value{} }
}

fn filter_first(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	items := iter_or_empty(val)
	if items.len > 0 {
		return items[0]
	}
	return Value.undefined()
}

fn filter_last(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if s := val.as_string() {
		runes := s.runes()
		if runes.len > 0 {
			return preserve_safety(val, runes[runes.len - 1].str())
		}
		return Value.undefined()
	}
	items := iter_or_empty(val)
	if items.len > 0 {
		return items[items.len - 1]
	}
	return Value.undefined()
}

fn filter_reverse(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if s := val.as_string() {
		return preserve_safety(val, s.runes().reverse().string())
	}
	if val.kind == .bytes_ {
		return Value.from_bytes(val.bytes_value.reverse())
	}
	if items := val.iter() {
		return Value.from_iterator('reversed', items.reverse())
	}
	return val
}

// deep_attr resolves dotted paths such as `a.b.0`.
fn deep_attr(v Value, path string) Value {
	mut cur := v
	for part in path.split('.') {
		if idx := parse_leading_int(part) {
			cur = cur.get_item(Value.from_int(idx))
		} else {
			cur = cur.get_attr(part)
		}
		if cur.is_undefined() {
			return cur
		}
	}
	return cur
}

fn parse_leading_int(s string) ?i64 {
	mut i := 0
	mut neg := false
	if i < s.len && s[i] in [`+`, `-`] {
		neg = s[i] == `-`
		i++
	}
	start := i
	for i < s.len && s[i].is_digit() {
		i++
	}
	if i == start {
		return none
	}
	n := strconv.parse_int(s[start..i], 10, 64) or { return none }
	return if neg { -n } else { n }
}

fn kwarg_bool(kwargs map[string]Value, name string) bool {
	if v := kwargs[name] {
		if b := v.as_bool() {
			return b
		}
	}
	return false
}

fn kwarg_string(kwargs map[string]Value, name string) string {
	if v := kwargs[name] {
		if s := v.as_string() {
			return s
		}
	}
	return ''
}

fn filter_sort(mut _ State, val Value, args []Value, kwargs map[string]Value) !Value {
	items := val.iter() or { return val }
	if args.len > 0 {
		return err_new(.too_many_arguments, 'too many arguments')
	}
	reverse := kwarg_bool(kwargs, 'reverse')
	case_sensitive := kwarg_bool(kwargs, 'case_sensitive')
	attr_name := kwarg_string(kwargs, 'attribute')
	mut result := items.clone()
	stable_sort(mut result, fn [reverse, case_sensitive, attr_name] (a0 Value, b0 Value) bool {
		mut a := a0
		mut b := b0
		if attr_name.len > 0 {
			a = deep_attr(a, attr_name)
			b = deep_attr(b, attr_name)
		}
		if !case_sensitive {
			if s1 := a.as_string() {
				if s2 := b.as_string() {
					cmp := str_compare(str_lower(s1), str_lower(s2))
					return if reverse { cmp > 0 } else { cmp < 0 }
				}
			}
		}
		cmp := a.compare(b) or { return false }
		return if reverse { cmp > 0 } else { cmp < 0 }
	})
	return Value.from_seq(result)
}

fn filter_join(mut state State, val Value, args []Value, _ map[string]Value) !Value {
	items := val.iter() or { return val }
	mut sep := ''
	mut sep_safe := false
	if args.len > 0 {
		sep = args[0].as_string() or { '' }
		sep_safe = args[0].is_safe()
	}
	if !state.auto_escape_enabled() {
		return Value.from_string(items.map(it.str()).join(sep))
	}
	mut output_safe := sep_safe
	if !output_safe {
		for item in items {
			if item.is_safe() {
				output_safe = true
				break
			}
		}
	}
	if !output_safe {
		return Value.from_string(items.map(it.str()).join(sep))
	}
	if !sep_safe && args.len > 0 {
		sep = format_for_safe_output(mut state, args[0], false)!
	}
	mut parts := []string{cap: items.len}
	for item in items {
		parts << format_for_safe_output(mut state, item, false)!
	}
	return Value.from_safe_string(parts.join(sep))
}

fn filter_list(mut state State, val Value, _ []Value, _ map[string]Value) !Value {
	if val.is_undefined() {
		if state.is_strict_or_semi_strict() && !val.is_silent_undefined() {
			return err_new(.invalid_operation, 'cannot convert value to list')
		}
		return Value.from_seq([]Value{})
	}
	return Value.from_seq(iter_or_empty(val))
}

fn filter_unique(mut _ State, val Value, _ []Value, kwargs map[string]Value) !Value {
	items := val.iter() or { return val }
	case_sensitive := kwarg_bool(kwargs, 'case_sensitive')
	mut attr_name := ''
	if attr := kwargs['attribute'] {
		attr_name = attr.as_string() or {
			return err_new(.invalid_operation, 'attribute must be a string')
		}
	}
	mut seen := map[string]bool{}
	mut result := []Value{}
	for item in items {
		cmp_val := if attr_name.len > 0 { deep_attr(item, attr_name) } else { item }
		mut key := ''
		if !case_sensitive {
			if s := cmp_val.as_string() {
				key = str_lower(s)
			} else {
				key = cmp_val.repr()
			}
		} else {
			key = cmp_val.repr()
		}
		if key !in seen {
			seen[key] = true
			result << item
		}
	}
	return Value.from_seq(result)
}

fn filter_min(mut _ State, val Value, _ []Value, kwargs map[string]Value) !Value {
	return min_max(val, kwargs, -1)
}

fn filter_max(mut _ State, val Value, _ []Value, kwargs map[string]Value) !Value {
	return min_max(val, kwargs, 1)
}

fn min_max(val Value, kwargs map[string]Value, want int) Value {
	items := iter_or_empty(val)
	if items.len == 0 {
		return Value.undefined()
	}
	case_sensitive := kwarg_bool(kwargs, 'case_sensitive')
	attr_name := kwarg_string(kwargs, 'attribute')
	key := fn [attr_name, case_sensitive] (v0 Value) Value {
		mut v := v0
		if attr_name.len > 0 {
			v = deep_attr(v, attr_name)
		}
		if !case_sensitive {
			if s := v.as_string() {
				return Value.from_string(str_lower(s))
			}
		}
		return v
	}
	mut best := items[0]
	mut best_key := key(items[0])
	for item in items[1..] {
		k := key(item)
		if cmp := k.compare(best_key) {
			if (want < 0 && cmp < 0) || (want > 0 && cmp > 0) {
				best = item
				best_key = k
			}
		}
	}
	return best
}

fn filter_sum(mut _ State, val Value, args []Value, _ map[string]Value) !Value {
	items := val.iter() or { return Value.from_int(0) }
	mut result := if args.len > 0 { args[0] } else { Value.from_int(0) }
	for item in items {
		result = result.add(item)!
	}
	return result
}

fn filter_batch(mut _ State, val Value, args []Value, kwargs map[string]Value) !Value {
	items := val.iter() or { return val }
	mut line_count := 1
	if args.len > 0 {
		if c := args[0].as_int() {
			if c > 0 {
				line_count = int(c)
			}
		}
	}
	if kwargs.len > 0 {
		return err_new(.too_many_arguments, 'too many keyword arguments')
	}
	fill_with := if args.len > 1 { args[1] } else { Value.undefined() }
	mut result := []Value{}
	for i := 0; i < items.len; i += line_count {
		end := math.min(i + line_count, items.len)
		mut batch := items[i..end].clone()
		if !fill_with.is_undefined() {
			for batch.len < line_count {
				batch << fill_with
			}
		}
		result << Value.from_seq(batch)
	}
	return Value.from_seq(result)
}

fn filter_slice(mut _ State, val Value, args []Value, _ map[string]Value) !Value {
	items := val.iter() or { return err_new(.invalid_operation, 'cannot slice non-iterable') }
	mut slice_count := 1
	if args.len > 0 {
		if c := args[0].as_int() {
			if c > 0 {
				slice_count = int(c)
			}
		}
	}
	fill_with := if args.len > 1 { args[1] } else { Value.undefined() }
	base_size := items.len / slice_count
	remainder := items.len % slice_count
	max_size := if remainder > 0 { base_size + 1 } else { base_size }
	mut result := []Value{}
	mut offset := 0
	for i in 0 .. slice_count {
		size := if i < remainder { base_size + 1 } else { base_size }
		mut slice := items[offset..offset + size].clone()
		if !fill_with.is_undefined() {
			for slice.len < max_size {
				slice << fill_with
			}
		}
		result << Value.from_seq(slice)
		offset += size
	}
	return Value.from_seq(result)
}

fn filter_map(mut state State, val Value, args []Value, kwargs map[string]Value) !Value {
	items := val.iter() or { return val }
	mut filter_name := ''
	if args.len > 0 {
		filter_name = args[0].as_string() or { '' }
	}
	mut attr_name := ''
	mut attr_value := Value.undefined()
	if attr := kwargs['attribute'] {
		attr_value = attr
		attr_name = attr.as_string() or { '' }
	}
	default_val := kwargs['default'] or { Value.undefined() }
	mut result := []Value{cap: items.len}
	for item in items {
		mut mapped := Value.undefined()
		if !attr_value.is_undefined() {
			mapped = if attr_name.len > 0 {
				deep_attr(item, attr_name)
			} else {
				item.get_item(attr_value)
			}
			if mapped.is_undefined() && !default_val.is_undefined() {
				mapped = default_val
			}
		} else if filter_name.len > 0 {
			f := state.get_filter(filter_name) or {
				return error('unknown filter: ${filter_name}')
			}
			mapped = f(mut state, item, args[1..], kwargs)!
		} else {
			return error("map filter requires 'attribute' or filter name argument")
		}
		result << mapped
	}
	return Value.from_seq(result)
}

fn normalize_test_name(name string) string {
	return match name {
		'==' { 'eq' }
		'!=' { 'ne' }
		'>' { 'gt' }
		'>=' { 'ge' }
		'<' { 'lt' }
		'<=' { 'le' }
		else { name }
	}
}

fn select_or_reject(mut state State, val Value, args []Value, want_select bool, attr bool) !Value {
	items := val.iter() or { return val }
	mut attr_name := ''
	mut test_offset := 0
	if attr {
		if args.len < 1 {
			kind := if want_select { 'selectattr' } else { 'rejectattr' }
			return error('${kind} requires attribute name')
		}
		attr_name = args[0].as_string() or { '' }
		test_offset = 1
	}
	mut test_name := ''
	if args.len > test_offset {
		if s := args[test_offset].as_string() {
			test_name = normalize_test_name(s)
		}
	}
	test_args := if args.len > test_offset + 1 { args[test_offset + 1..] } else { []Value{} }
	mut result := []Value{}
	for item in items {
		subject := if attr { item.get_attr(attr_name) } else { item }
		mut passed := false
		if test_name.len > 0 {
			t := state.get_test(test_name) or { return error('unknown test: ${test_name}') }
			passed = t(mut state, subject, test_args)!
		} else {
			passed = subject.is_true()
		}
		if passed == want_select {
			result << item
		}
	}
	return Value.from_seq(result)
}

fn filter_select(mut state State, val Value, args []Value, _ map[string]Value) !Value {
	return select_or_reject(mut state, val, args, true, false)
}

fn filter_reject(mut state State, val Value, args []Value, _ map[string]Value) !Value {
	return select_or_reject(mut state, val, args, false, false)
}

fn filter_selectattr(mut state State, val Value, args []Value, _ map[string]Value) !Value {
	return select_or_reject(mut state, val, args, true, true)
}

fn filter_rejectattr(mut state State, val Value, args []Value, _ map[string]Value) !Value {
	return select_or_reject(mut state, val, args, false, true)
}

fn group_by_value(item Value, attr_name string, default_val Value) Value {
	grouper := deep_attr(item, attr_name)
	return if grouper.is_undefined() { default_val } else { grouper }
}

fn case_rank(s string) int {
	return if s == str_lower(s) { 1 } else { 0 }
}

fn compare_group_by(a Value, b Value, case_sensitive bool) int {
	if !case_sensitive {
		if s1 := a.as_string() {
			if s2 := b.as_string() {
				lower_cmp := str_compare(str_lower(s1), str_lower(s2))
				if lower_cmp != 0 {
					return lower_cmp
				}
				if s1 != s2 {
					r1 := case_rank(s1)
					r2 := case_rank(s2)
					if r1 != r2 {
						return if r1 < r2 { -1 } else { 1 }
					}
					return str_compare(s1, s2)
				}
				return 0
			}
		}
	}
	if cmp := a.compare(b) {
		return cmp
	}
	return str_compare(a.repr(), b.repr())
}

fn group_by_equal(a Value, b Value, case_sensitive bool) bool {
	if !case_sensitive {
		if s1 := a.as_string() {
			if s2 := b.as_string() {
				return str_lower(s1) == str_lower(s2)
			}
		}
	}
	if cmp := a.compare(b) {
		return cmp == 0
	}
	return a.repr() == b.repr()
}

struct GroupObject {
	ObjectBase
	grouper Value
	list    []Value
}

fn (g &GroupObject) get_attr(name string) Value {
	return match name {
		'grouper' { g.grouper }
		'list' { Value.from_seq(g.list) }
		else { Value.undefined() }
	}
}

fn (g &GroupObject) iterate() ?[]Value {
	return [g.grouper, Value.from_seq(g.list)]
}

fn (g &GroupObject) object_len() int {
	return 2
}

fn (g &GroupObject) get_item(key Value) ?Value {
	if idx := key.as_int() {
		if idx == 0 {
			return g.grouper
		}
		if idx == 1 {
			return Value.from_seq(g.list)
		}
	}
	return Value.undefined()
}

fn (g &GroupObject) to_str() string {
	return '(${g.grouper.repr()}, ${Value.from_seq(g.list).repr()})'
}

fn filter_groupby(mut _ State, val Value, args []Value, kwargs map[string]Value) !Value {
	items := val.iter() or { return val }
	mut attr_name := ''
	if args.len > 0 {
		attr_name = args[0].as_string() or { '' }
	}
	if attr_kw := kwargs['attribute'] {
		if s := attr_kw.as_string() {
			attr_name = s
		}
	}
	if attr_name.len == 0 {
		return error('groupby requires attribute name')
	}
	mut default_val := kwargs['default'] or { Value.undefined() }
	if args.len > 1 && default_val.is_undefined() {
		default_val = args[1]
	}
	case_sensitive := kwarg_bool(kwargs, 'case_sensitive')
	mut sorted := items.clone()
	stable_sort(mut sorted, fn [attr_name, default_val, case_sensitive] (a Value, b Value) bool {
		left := group_by_value(a, attr_name, default_val)
		right := group_by_value(b, attr_name, default_val)
		return compare_group_by(left, right, case_sensitive) < 0
	})
	mut result := []Value{}
	mut current_grouper := Value.undefined()
	mut current_list := []Value{}
	mut has_group := false
	for item in sorted {
		group_value := group_by_value(item, attr_name, default_val)
		if !has_group {
			current_grouper = group_value
			current_list = [item]
			has_group = true
			continue
		}
		if !group_by_equal(current_grouper, group_value, case_sensitive) {
			result << Value.from_object(&GroupObject{
				grouper: current_grouper
				list:    current_list
			})
			current_grouper = group_value
			current_list = [item]
			continue
		}
		current_grouper = group_value
		current_list << item
	}
	if has_group {
		result << Value.from_object(&GroupObject{
			grouper: current_grouper
			list:    current_list
		})
	}
	return Value.from_seq(result)
}

struct ChainObject {
	ObjectBase
	items []Value
}

fn (c &ChainObject) iterate() ?[]Value {
	return c.items
}

fn (c &ChainObject) object_len() int {
	return c.items.len
}

fn (c &ChainObject) get_item(key Value) ?Value {
	if idx0 := key.as_int() {
		mut idx := idx0
		if idx < 0 {
			idx += c.items.len
		}
		if idx >= 0 && idx < c.items.len {
			return c.items[idx]
		}
	}
	return Value.undefined()
}

fn filter_chain(mut _ State, val Value, args []Value, _ map[string]Value) !Value {
	mut all_values := [val]
	all_values << args
	mut all_maps := true
	mut all_seq := true
	for v in all_values {
		if _ := v.as_map() {
		} else {
			all_maps = false
		}
		if _ := v.as_slice() {
		} else {
			all_seq = false
		}
	}
	if all_maps {
		mut merged := map[string]Value{}
		for v in all_values {
			m := v.as_map() or { continue }
			for k, item in m {
				merged[k] = item
			}
		}
		return Value.from_map(merged)
	}
	mut items := iter_or_empty(val).clone()
	for arg in args {
		if arg_items := arg.iter() {
			items << arg_items
		}
	}
	if all_seq {
		return Value.from_seq(items)
	}
	return Value.from_object(&ChainObject{
		items: items
	})
}

fn filter_zip(mut _ State, val Value, args []Value, _ map[string]Value) !Value {
	mut seqs := [][]Value{}
	mut min_len := max_int
	mut all := [val]
	all << args
	for v in all {
		items := v.iter() or {
			min_len = 0
			break
		}
		seqs << items
		if items.len < min_len {
			min_len = items.len
		}
	}
	if min_len == 0 || min_len == max_int {
		return Value.from_seq([]Value{})
	}
	mut result := []Value{cap: min_len}
	for i in 0 .. min_len {
		result << Value.from_tuple(seqs.map(it[i]))
	}
	return Value.from_seq(result)
}

fn filter_abs(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if i := val.as_int() {
		if i < 0 {
			return Value.from_int(-i)
		}
		return val
	}
	if f := val.as_float() {
		if f < 0 {
			return Value.from_float(-f)
		}
		return val
	}
	return val
}

fn number_filter_args(args []Value, kwargs map[string]Value, names []string) !map[string]Value {
	if args.len > names.len {
		return err_new(.too_many_arguments, 'too many arguments')
	}
	mut params := map[string]Value{}
	for i, arg in args {
		params[names[i]] = arg
	}
	for name, arg in kwargs {
		if name in params || name !in names {
			return err_new(.too_many_arguments, "unknown keyword argument '${name}'")
		}
		params[name] = arg
	}
	return params
}

fn assert_not_undefined(state &State, val Value) ! {
	if state.is_strict_or_semi_strict() && val.is_undefined() && !val.is_silent_undefined() {
		return err_new(.undefined_var, 'undefined value')
	}
}

fn parse_int_with_base(s string, base i64) ?i64 {
	prefix := match base {
		2 { '0b' }
		8 { '0o' }
		16 { '0x' }
		else { '' }
	}
	if base < 2 || base > 36 {
		return none
	}
	mut neg := false
	mut digits := s
	if digits.starts_with('-') {
		neg = true
		digits = digits[1..]
	} else if digits.starts_with('+') {
		digits = digits[1..]
	}
	if prefix.len > 0 && digits.len >= prefix.len && digits[..prefix.len].to_lower() == prefix {
		digits = digits[prefix.len..]
	}
	if digits.len == 0 {
		return none
	}
	mut n := u64(0)
	limit := if neg { u64(9223372036854775808) } else { u64(9223372036854775807) }
	for c in digits {
		d := digit_value(c)
		if d >= base {
			return none
		}
		if n > (limit - u64(d)) / u64(base) {
			return none
		}
		n = n * u64(base) + u64(d)
	}
	if neg {
		if n == u64(9223372036854775808) {
			return min_i64
		}
		return -i64(n)
	}
	return i64(n)
}

fn is_valid_float_literal(s string) bool {
	mut t := s
	if t.starts_with('+') || t.starts_with('-') {
		t = t[1..]
	}
	lower := t.to_lower()
	if lower in ['inf', 'infinity', 'nan'] {
		return true
	}
	mut i := 0
	mut digits := 0
	for i < t.len && t[i].is_digit() {
		i++
		digits++
	}
	if i < t.len && t[i] == `.` {
		i++
		for i < t.len && t[i].is_digit() {
			i++
			digits++
		}
	}
	if digits == 0 {
		return false
	}
	if i < t.len && (t[i] == `e` || t[i] == `E`) {
		i++
		if i < t.len && (t[i] == `+` || t[i] == `-`) {
			i++
		}
		exp_start := i
		for i < t.len && t[i].is_digit() {
			i++
		}
		if i == exp_start {
			return false
		}
	}
	return i == t.len
}

fn parse_float_str(s string) !f64 {
	if !is_valid_float_literal(s) {
		return error('strconv.ParseFloat: parsing ${go_quote(s)}: invalid syntax')
	}
	mut t := s.to_lower()
	neg := t.starts_with('-')
	if t.starts_with('+') || t.starts_with('-') {
		t = t[1..]
	}
	if t == 'inf' || t == 'infinity' {
		return if neg { math.inf(-1) } else { math.inf(1) }
	}
	if t == 'nan' {
		return math.nan()
	}
	f := strconv.atof64(s) or {
		return error('strconv.ParseFloat: parsing ${go_quote(s)}: invalid syntax')
	}
	return f
}

fn filter_int(mut state State, val Value, args []Value, kwargs map[string]Value) !Value {
	params := number_filter_args(args, kwargs, ['default', 'base'])!
	def := params['default'] or { Value.undefined() }
	has_default := 'default' in params
	mut base := i64(10)
	if b := params['base'] {
		base = b.as_int() or { return err_new(.invalid_operation, 'base must be an integer') }
	}
	if val.is_undefined() || val.is_none() {
		assert_not_undefined(state, val)!
		if has_default {
			return def
		}
		return Value.from_int(0)
	}
	if i := val.as_int() {
		return Value.from_int(i)
	}
	if f := val.as_float() {
		return Value.from_int(i64(f))
	}
	if b := val.as_bool() {
		return Value.from_int(if b { 1 } else { 0 })
	}
	mut conv_err := IError(none)
	if s := val.as_string() {
		if i := parse_int_with_base(s, base) {
			return Value.from_int(i)
		}
		if f := parse_float_str(s) {
			return Value.from_int(i64(f))
		} else {
			conv_err = err_new(.invalid_operation, err.msg())
		}
	} else {
		conv_err = err_new(.invalid_operation, 'cannot convert ${val.kind} to integer')
	}
	if has_default {
		return def
	}
	return conv_err
}

fn filter_float(mut state State, val Value, args []Value, kwargs map[string]Value) !Value {
	params := number_filter_args(args, kwargs, ['default'])!
	def := params['default'] or { Value.undefined() }
	has_default := 'default' in params
	if val.is_undefined() || val.is_none() {
		assert_not_undefined(state, val)!
		if has_default {
			return def
		}
		return Value.from_float(0.0)
	}
	if f := val.as_float() {
		return Value.from_float(f)
	}
	if b := val.as_bool() {
		return Value.from_float(if b { 1.0 } else { 0.0 })
	}
	mut conv_err := IError(none)
	if s := val.as_string() {
		if f := parse_float_str(s) {
			return Value.from_float(f)
		} else {
			conv_err = err_new(.invalid_operation, err.msg())
		}
	} else {
		conv_err = err_new(.invalid_operation, 'cannot convert ${val.kind} to float')
	}
	if has_default {
		return def
	}
	return conv_err
}

fn round_half_even(x f64) f64 {
	r := math.round(x)
	if math.abs(x - math.trunc(x)) == 0.5 {
		return 2.0 * math.round(x / 2.0)
	}
	return r
}

fn filter_round(mut _ State, val Value, args []Value, kwargs map[string]Value) !Value {
	if args.len > 1 {
		return err_new(.too_many_arguments, 'too many arguments')
	}
	if kwargs.len > 0 {
		return err_new(.too_many_arguments, 'too many keyword arguments')
	}
	if val.is_actual_int() {
		return val
	}
	mut f := val.as_float() or {
		return err_new(.invalid_operation, 'cannot round value (${val.kind})')
	}
	mut precision := 0
	if args.len > 0 {
		p := args[0].as_int() or {
			return err_new(.invalid_operation, 'precision must be an integer')
		}
		precision = int(p)
	}
	if math.is_inf(f, 0) || math.is_nan(f) {
		return Value.from_float(f)
	}
	if precision >= 0 {
		if precision <= 1074 {
			formatted := c_format_float('%.${precision}f', f)
			f = strconv.atof64(formatted) or { f }
		}
	} else {
		if precision <= -309 {
			return Value.from_float(math.copysign(0, f))
		}
		scale := math.pow(10, f64(-precision))
		rounded := round_half_even(f / scale) * scale
		if math.is_inf(rounded, 0) {
			return err_new(.invalid_operation, 'rounded value is too large to represent')
		}
		f = if rounded == 0 { math.copysign(0, f) } else { rounded }
	}
	return Value.from_float(f)
}

fn filter_items(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if m := val.as_map() {
		mut result := []Value{}
		for k in value_sorted_keys(m) {
			result << Value.from_tuple([Value.from_string(k), m[k]])
		}
		return Value.from_seq(result)
	}
	return Value.from_seq([]Value{})
}

fn filter_dictsort(mut _ State, val Value, args []Value, kwargs map[string]Value) !Value {
	m := val.as_map() or { return Value.from_seq([]Value{}) }
	if args.len > 0 {
		return err_new(.too_many_arguments, 'too many arguments')
	}
	by_value := kwarg_string(kwargs, 'by') == 'value'
	reverse := kwarg_bool(kwargs, 'reverse')
	case_sensitive := kwarg_bool(kwargs, 'case_sensitive')
	cmp_values := fn [case_sensitive] (a Value, b Value) int {
		if !case_sensitive {
			if s1 := a.as_string() {
				if s2 := b.as_string() {
					lower_cmp := str_compare(str_lower(s1), str_lower(s2))
					if lower_cmp != 0 {
						return lower_cmp
					}
					return str_compare(s1, s2)
				}
			}
		}
		if cmp := a.compare(b) {
			return cmp
		}
		return str_compare(a.repr(), b.repr())
	}
	mut keys := value_sorted_keys(m)
	sort_strings_by(mut keys, fn [m, by_value, reverse, cmp_values] (a string, b string) bool {
		cmp := if by_value {
			cmp_values(m[a], m[b])
		} else {
			cmp_values(Value.from_string(a), Value.from_string(b))
		}
		return if reverse { cmp > 0 } else { cmp < 0 }
	})
	mut result := []Value{}
	for k in keys {
		result << Value.from_tuple([Value.from_string(k), m[k]])
	}
	return Value.from_seq(result)
}

fn filter_attr(mut _ State, val Value, args []Value, _ map[string]Value) !Value {
	if args.len < 1 {
		return error('attr filter requires attribute name')
	}
	name := args[0].as_string() or { '' }
	return val.get_attr(name)
}

fn filter_indent(mut _ State, val Value, args []Value, kwargs0 map[string]Value) !Value {
	s0 := val.as_string() or { return val }
	mut kwargs := kwargs0.clone()
	mut width := 4
	if args.len > 0 {
		if w := args[0].as_int() {
			width = int(w)
		}
	} else if v := kwargs['width'] {
		if w := v.as_int() {
			width = int(w)
		}
		kwargs.delete('width')
	}
	mut first := false
	if args.len > 1 {
		if b := args[1].as_bool() {
			first = b
		}
	} else if v := kwargs['first'] {
		if b := v.as_bool() {
			first = b
		}
		kwargs.delete('first')
	}
	mut blank := false
	if args.len > 2 {
		if b := args[2].as_bool() {
			blank = b
		}
	} else if v := kwargs['blank'] {
		if b := v.as_bool() {
			blank = b
		}
		kwargs.delete('blank')
	}
	if kwargs.len > 0 {
		return err_new(.too_many_arguments, 'too many keyword arguments')
	}
	mut s := s0.trim_string_right('\n')
	s = s.trim_string_right('\r')
	indent := ' '.repeat(math.max(width, 0))
	mut lines := s.split('\n')
	for i, line in lines {
		if i == 0 && !first {
			continue
		}
		if line.len == 0 && !blank {
			continue
		}
		lines[i] = indent + line
	}
	return preserve_safety(val, lines.join('\n'))
}

fn filter_pprint(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	return Value.from_string(pprint_value(val, 0))
}

fn pprint_value(val Value, indent int) string {
	pad := ' '.repeat(indent)
	if val.kind == .seq {
		if seq_items := val.as_slice() {
			if seq_items.len == 0 {
				return '[]'
			}
			mut b := strings.new_builder(64)
			b.write_string('[\n')
			for item in seq_items {
				b.write_string(' '.repeat(indent + 4))
				b.write_string(pprint_value(item, indent + 4))
				b.write_string(',\n')
			}
			b.write_string(pad)
			b.write_string(']')
			return b.str()
		}
	}
	if val.kind == .map_ {
		if m := val.as_map() {
			if m.len == 0 {
				return '{}'
			}
			mut b := strings.new_builder(64)
			b.write_string('{\n')
			for k in value_sorted_keys(m) {
				b.write_string(' '.repeat(indent + 4))
				b.write_string('${Value.from_string(k).repr()}: ${pprint_value(m[k], indent + 4)},')
				b.write_string('\n')
			}
			b.write_string(pad)
			b.write_string('}')
			return b.str()
		}
	}
	return val.repr()
}

fn filter_tojson(mut _ State, val Value, args []Value, kwargs map[string]Value) !Value {
	mut indent := ''
	if args.len > 0 {
		if b := args[0].as_bool() {
			if b {
				indent = '  '
			}
		} else if i := args[0].as_int() {
			indent = ' '.repeat(int(i))
		}
	}
	if i := kwargs['indent'] {
		if b := i.as_bool() {
			if b {
				indent = '  '
			}
		} else if n := i.as_int() {
			indent = ' '.repeat(int(n))
		}
	}
	mut data := val.to_json(indent, true)
	if indent.len == 0 {
		data = add_compact_json_spaces(data)
	}
	return Value.from_safe_string(data.replace("'", '\\u0027'))
}

fn add_compact_json_spaces(data string) string {
	mut b := strings.new_builder(data.len + data.len / 8)
	mut in_string := false
	mut escaped := false
	for ch in data {
		b.write_u8(ch)
		if in_string {
			if escaped {
				escaped = false
			} else if ch == `\\` {
				escaped = true
			} else if ch == `"` {
				in_string = false
			}
			continue
		}
		if ch == `"` {
			in_string = true
		} else if ch == `,` || ch == `:` {
			b.write_u8(` `)
		}
	}
	return b.str()
}

fn urlencode_string(input string) string {
	mut b := strings.new_builder(input.len)
	for c in input {
		if c.is_letter() || c.is_digit() || c in [`-`, `_`, `.`, `~`, `/`] {
			b.write_u8(c)
		} else {
			b.write_string('%${c:02X}')
		}
	}
	return b.str()
}

fn filter_urlencode(mut _ State, val Value, _ []Value, _ map[string]Value) !Value {
	if m := val.as_map() {
		mut parts := []string{}
		for k in value_sorted_keys(m) {
			v := m[k]
			if v.is_none() {
				continue
			}
			parts << urlencode_string(k) + '=' + urlencode_string(v.str())
		}
		return Value.from_string(parts.join('&'))
	}
	s := val.as_string() or { val.str() }
	return Value.from_string(urlencode_string(s))
}
