module j2

import strconv
import strings

struct JsonParser {
	src string
mut:
	pos int
}

// Value.from_json parses a JSON document into a Value. Integer literals stay
// integers when they fit into an i64, otherwise numbers become floats.
pub fn Value.from_json(source string) !Value {
	mut p := JsonParser{
		src: source
	}
	p.skip_ws()
	v := p.parse_value()!
	p.skip_ws()
	if p.pos != p.src.len {
		return error('trailing characters in JSON at offset ${p.pos}')
	}
	return v
}

fn (mut p JsonParser) skip_ws() {
	for p.pos < p.src.len && p.src[p.pos] in [` `, `\t`, `\n`, `\r`] {
		p.pos++
	}
}

fn (mut p JsonParser) parse_value() !Value {
	if p.pos >= p.src.len {
		return error('unexpected end of JSON')
	}
	c := p.src[p.pos]
	match c {
		`{` {
			return p.parse_object()
		}
		`[` {
			return p.parse_array()
		}
		`"` {
			return Value.from_string(p.parse_string()!)
		}
		`t` {
			return p.parse_literal('true', Value.from_bool(true))
		}
		`f` {
			return p.parse_literal('false', Value.from_bool(false))
		}
		`n` {
			return p.parse_literal('null', Value.from_none())
		}
		else {
			if c == `-` || c.is_digit() {
				return p.parse_number()
			}
			return error('unexpected character `${c.ascii_str()}` in JSON at offset ${p.pos}')
		}
	}
}

fn (mut p JsonParser) parse_literal(word string, v Value) !Value {
	if p.src[p.pos..].starts_with(word) {
		p.pos += word.len
		return v
	}
	return error('invalid JSON literal at offset ${p.pos}')
}

fn (mut p JsonParser) parse_number() !Value {
	start := p.pos
	if p.src[p.pos] == `-` {
		p.pos++
	}
	mut is_float := false
	for p.pos < p.src.len {
		c := p.src[p.pos]
		if c.is_digit() {
			p.pos++
		} else if c in [`.`, `e`, `E`, `+`, `-`] {
			is_float = true
			p.pos++
		} else {
			break
		}
	}
	text := p.src[start..p.pos]
	if !is_float {
		if i := strconv.parse_int(text, 10, 64) {
			return Value.from_int(i)
		}
	}
	f := strconv.atof64(text) or { return error('invalid JSON number `${text}`') }
	return Value.from_float(f)
}

fn (mut p JsonParser) parse_string() !string {
	p.pos++
	mut b := strings.new_builder(16)
	for p.pos < p.src.len {
		c := p.src[p.pos]
		if c == `"` {
			p.pos++
			return b.str()
		}
		if c == `\\` {
			p.pos++
			if p.pos >= p.src.len {
				break
			}
			e := p.src[p.pos]
			p.pos++
			match e {
				`"` { b.write_u8(`"`) }
				`\\` { b.write_u8(`\\`) }
				`/` { b.write_u8(`/`) }
				`b` { b.write_u8(0x08) }
				`f` { b.write_u8(0x0c) }
				`n` { b.write_u8(`\n`) }
				`r` { b.write_u8(`\r`) }
				`t` { b.write_u8(`\t`) }
				`u` {
					mut code := p.parse_hex4()!
					if code >= 0xd800 && code < 0xdc00 && p.src[p.pos..].starts_with('\\u') {
						p.pos += 2
						low := p.parse_hex4()!
						code = 0x10000 + ((code - 0xd800) << 10) + (low - 0xdc00)
					}
					b.write_rune(rune(code))
				}
				else { return error('invalid JSON escape') }
			}
			continue
		}
		b.write_u8(c)
		p.pos++
	}
	return error('unterminated JSON string')
}

fn (mut p JsonParser) parse_hex4() !u32 {
	if p.pos + 4 > p.src.len {
		return error('invalid unicode escape')
	}
	code := strconv.parse_uint(p.src[p.pos..p.pos + 4], 16, 32) or {
		return error('invalid unicode escape')
	}
	p.pos += 4
	return u32(code)
}

fn (mut p JsonParser) parse_array() !Value {
	p.pos++
	mut items := []Value{}
	p.skip_ws()
	if p.pos < p.src.len && p.src[p.pos] == `]` {
		p.pos++
		return Value.from_seq(items)
	}
	for {
		p.skip_ws()
		items << p.parse_value()!
		p.skip_ws()
		if p.pos >= p.src.len {
			return error('unterminated JSON array')
		}
		if p.src[p.pos] == `,` {
			p.pos++
			continue
		}
		if p.src[p.pos] == `]` {
			p.pos++
			break
		}
		return error('expected `,` or `]` in JSON array')
	}
	return Value.from_seq(items)
}

fn (mut p JsonParser) parse_object() !Value {
	p.pos++
	mut m := map[string]Value{}
	p.skip_ws()
	if p.pos < p.src.len && p.src[p.pos] == `}` {
		p.pos++
		return Value.from_map(m)
	}
	for {
		p.skip_ws()
		if p.pos >= p.src.len || p.src[p.pos] != `"` {
			return error('expected JSON object key')
		}
		key := p.parse_string()!
		p.skip_ws()
		if p.pos >= p.src.len || p.src[p.pos] != `:` {
			return error('expected `:` in JSON object')
		}
		p.pos++
		p.skip_ws()
		m[key] = p.parse_value()!
		p.skip_ws()
		if p.pos >= p.src.len {
			return error('unterminated JSON object')
		}
		if p.src[p.pos] == `,` {
			p.pos++
			continue
		}
		if p.src[p.pos] == `}` {
			p.pos++
			break
		}
		return error('expected `,` or `}` in JSON object')
	}
	return Value.from_map(m)
}

// to_json serializes a value like Go's encoding/json does for native data
// (sorted map keys, no HTML escaping).
pub fn (v Value) to_json(indent string, escape_html bool) string {
	mut b := strings.new_builder(64)
	value_write_json(mut b, v, indent, 0, escape_html)
	return b.str()
}

fn value_write_json(mut b strings.Builder, v Value, indent string, depth int, eh bool) {
	if m := v.as_map() {
		value_write_json_map(mut b, m, indent, depth, eh)
		return
	}
	match v.kind {
		.undefined, .none {
			b.write_string('null')
		}
		.bool_ {
			b.write_string(if v.bool_value { 'true' } else { 'false' })
		}
		.number {
			if v.is_actual_int() {
				b.write_string(v.int_value.str())
			} else if v.big_value.len > 0 {
				b.write_string(v.big_value)
			} else {
				b.write_string(value_json_float(v.float_value))
			}
		}
		.string_ {
			value_write_json_string(mut b, v.string_value, eh)
		}
		.seq {
			if v.obj == none {
				items := v.seq_value
				if items.len == 0 {
					b.write_string('[]')
					return
				}
				b.write_u8(`[`)
				for i, item in items {
					if i > 0 {
						b.write_u8(`,`)
					}
					value_json_newline(mut b, indent, depth + 1)
					value_write_json(mut b, item, indent, depth + 1, eh)
				}
				value_json_newline(mut b, indent, depth)
				b.write_u8(`]`)
			} else {
				value_write_json_string(mut b, v.str(), eh)
			}
		}
		else {
			value_write_json_string(mut b, v.str(), eh)
		}
	}
}

fn value_write_json_map(mut b strings.Builder, m map[string]Value, indent string, depth int, eh bool) {
	if m.len == 0 {
		b.write_string('{}')
		return
	}
	b.write_u8(`{`)
	for i, k in value_sorted_keys(m) {
		if i > 0 {
			b.write_u8(`,`)
		}
		value_json_newline(mut b, indent, depth + 1)
		value_write_json_string(mut b, k, eh)
		b.write_u8(`:`)
		if indent.len > 0 {
			b.write_u8(` `)
		}
		value_write_json(mut b, m[k], indent, depth + 1, eh)
	}
	value_json_newline(mut b, indent, depth)
	b.write_u8(`}`)
}

fn value_json_newline(mut b strings.Builder, indent string, depth int) {
	if indent.len == 0 {
		return
	}
	b.write_u8(`\n`)
	for _ in 0 .. depth {
		b.write_string(indent)
	}
}

fn value_json_float(f f64) string {
	if f == 0 {
		return '0'
	}
	abs := if f < 0 { -f } else { f }
	if abs < 1e-6 || abs >= 1e21 {
		sci := strconv.ftoa_64(f)
		mantissa, exp := sci.split_once('e') or { return sci }
		mut e := exp
		if e.len == 4 && e[1] == `0` {
			e = e[..1] + e[2..]
		}
		return mantissa + 'e' + e
	}
	s := value_format_float_g_threshold(f, 21)
	return s
}

fn value_format_float_g_threshold(d f64, threshold int) string {
	sci := strconv.ftoa_64(d)
	mantissa, exp_part := sci.split_once('e') or { return sci }
	exp := exp_part.int()
	if exp < -4 || exp >= threshold {
		return sci
	}
	neg := mantissa.starts_with('-')
	digits := mantissa.trim_left('-').replace('.', '')
	mut out := strings.new_builder(digits.len + 8)
	if neg {
		out.write_string('-')
	}
	dp := exp + 1
	if dp <= 0 {
		out.write_string('0.')
		out.write_string('0'.repeat(-dp))
		out.write_string(digits)
	} else if dp >= digits.len {
		out.write_string(digits)
		out.write_string('0'.repeat(dp - digits.len))
	} else {
		out.write_string(digits[..dp])
		out.write_string('.')
		out.write_string(digits[dp..])
	}
	return out.str()
}

fn value_write_json_string(mut b strings.Builder, s string, eh bool) {
	b.write_u8(`"`)
	for r in s.runes() {
		match r {
			`"` {
				b.write_string('\\"')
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
				if eh && (r == `<` || r == `>` || r == `&`) {
					b.write_string('\\u00${u32(r):02x}')
				} else if r < 0x20 {
					b.write_string('\\u00${u32(r):02x}')
				} else if r == 0x2028 || r == 0x2029 {
					b.write_string('\\u${u32(r):04x}')
				} else {
					b.write_rune(r)
				}
			}
		}
	}
	b.write_u8(`"`)
}
