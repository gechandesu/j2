module j2

import strings

const rune_error = rune(0xfffd)
const hex_digits = '0123456789abcdef'

// decode_rune decodes the UTF-8 rune starting at byte index i.
// Invalid sequences decode as U+FFFD with a width of 1, like Go.
fn decode_rune(s string, i int) (rune, int) {
	if i >= s.len {
		return rune_error, 0
	}
	b0 := s[i]
	if b0 < 0x80 {
		return rune(b0), 1
	}
	mut need := 0
	mut min := u32(0)
	mut r := u32(0)
	if b0 & 0xe0 == 0xc0 {
		need = 1
		min = 0x80
		r = u32(b0 & 0x1f)
	} else if b0 & 0xf0 == 0xe0 {
		need = 2
		min = 0x800
		r = u32(b0 & 0x0f)
	} else if b0 & 0xf8 == 0xf0 {
		need = 3
		min = 0x10000
		r = u32(b0 & 0x07)
	} else {
		return rune_error, 1
	}
	if i + need >= s.len {
		return rune_error, 1
	}
	for k in 1 .. need + 1 {
		b := s[i + k]
		if b & 0xc0 != 0x80 {
			return rune_error, 1
		}
		r = (r << 6) | u32(b & 0x3f)
	}
	if r < min || r > 0x10ffff || (r >= 0xd800 && r <= 0xdfff) {
		return rune_error, 1
	}
	return rune(r), need + 1
}

// decode_last_rune decodes the final rune of s.
fn decode_last_rune(s string) (rune, int) {
	if s.len == 0 {
		return rune_error, 0
	}
	if s[s.len - 1] < 0x80 {
		return rune(s[s.len - 1]), 1
	}
	mut start := s.len - 1
	lim := if s.len - 4 > 0 { s.len - 4 } else { 0 }
	for start > lim && s[start] & 0xc0 == 0x80 {
		start--
	}
	r, size := decode_rune(s, start)
	if start + size != s.len {
		return rune_error, 1
	}
	return r, size
}

fn encode_rune(mut sb strings.Builder, r rune) {
	mut c := u32(r)
	if c > 0x10ffff || (c >= 0xd800 && c <= 0xdfff) {
		c = 0xfffd
	}
	if c < 0x80 {
		sb.write_u8(u8(c))
	} else if c < 0x800 {
		sb.write_u8(u8(0xc0 | (c >> 6)))
		sb.write_u8(u8(0x80 | (c & 0x3f)))
	} else if c < 0x10000 {
		sb.write_u8(u8(0xe0 | (c >> 12)))
		sb.write_u8(u8(0x80 | ((c >> 6) & 0x3f)))
		sb.write_u8(u8(0x80 | (c & 0x3f)))
	} else {
		sb.write_u8(u8(0xf0 | (c >> 18)))
		sb.write_u8(u8(0x80 | ((c >> 12) & 0x3f)))
		sb.write_u8(u8(0x80 | ((c >> 6) & 0x3f)))
		sb.write_u8(u8(0x80 | (c & 0x3f)))
	}
}

// is_space mirrors Go's unicode.IsSpace.
fn is_space(r rune) bool {
	return match u32(r) {
		`\t`, `\n`, 0x0b, 0x0c, `\r`, ` `, 0x85, 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f,
		0x3000 {
			true
		}
		else {
			u32(r) >= 0x2000 && u32(r) <= 0x200a
		}
	}
}

// is_horizontal_space reports whether r is whitespace other than a newline.
fn is_horizontal_space(r rune) bool {
	return is_space(r) && r != `\n` && r != `\r`
}

fn trim_left_func(s string, f fn (rune) bool) string {
	mut i := 0
	for i < s.len {
		r, size := decode_rune(s, i)
		if !f(r) {
			break
		}
		i += size
	}
	return s[i..]
}

fn trim_right_func(s string, f fn (rune) bool) string {
	mut end := s.len
	for end > 0 {
		r, size := decode_last_rune(s[..end])
		if !f(r) {
			break
		}
		end -= size
	}
	return s[..end]
}

// is_print approximates Go's strconv.IsPrint.
fn is_print(r rune) bool {
	c := u32(r)
	if c < 0x20 || c == 0x7f {
		return false
	}
	if c < 0x7f {
		return true
	}
	if c < 0xa1 || c == 0xad {
		return false
	}
	if is_space(r) {
		return false
	}
	if (c >= 0x200b && c <= 0x200f) || (c >= 0x202a && c <= 0x202e)
		|| (c >= 0x2060 && c <= 0x206f) || c == 0xfeff || (c >= 0xfff9 && c <= 0xfffb)
		|| (c >= 0xd800 && c <= 0xdfff) || (c >= 0xe000 && c <= 0xf8ff) || c > 0x10ffff {
		return false
	}
	return true
}

fn write_escaped_rune(mut sb strings.Builder, r rune, quote_char u8) {
	c := u32(r)
	if c == u32(quote_char) || c == `\\` {
		sb.write_u8(`\\`)
		sb.write_u8(u8(c))
		return
	}
	if is_print(r) {
		encode_rune(mut sb, r)
		return
	}
	match c {
		0x07 {
			sb.write_string('\\a')
		}
		0x08 {
			sb.write_string('\\b')
		}
		0x0c {
			sb.write_string('\\f')
		}
		`\n` {
			sb.write_string('\\n')
		}
		`\r` {
			sb.write_string('\\r')
		}
		`\t` {
			sb.write_string('\\t')
		}
		0x0b {
			sb.write_string('\\v')
		}
		else {
			if c < ` ` || c == 0x7f {
				sb.write_string('\\x')
				sb.write_u8(hex_digits[c >> 4])
				sb.write_u8(hex_digits[c & 0xf])
			} else if c < 0x10000 {
				sb.write_string('\\u')
				for shift := 12; shift >= 0; shift -= 4 {
					sb.write_u8(hex_digits[(c >> u32(shift)) & 0xf])
				}
			} else {
				sb.write_string('\\U')
				for shift := 28; shift >= 0; shift -= 4 {
					sb.write_u8(hex_digits[(c >> u32(shift)) & 0xf])
				}
			}
		}
	}
}

// lexer_quote mirrors Go's %q formatting of strings (strconv.Quote).
fn lexer_quote(s string) string {
	mut sb := strings.new_builder(s.len + 2)
	sb.write_u8(`"`)
	mut i := 0
	for i < s.len {
		r, size := decode_rune(s, i)
		if r == rune_error && size == 1 {
			b := s[i]
			sb.write_string('\\x')
			sb.write_u8(hex_digits[b >> 4])
			sb.write_u8(hex_digits[b & 0xf])
		} else {
			write_escaped_rune(mut sb, r, `"`)
		}
		i += size
	}
	sb.write_u8(`"`)
	return sb.str()
}

// lexer_quote_rune mirrors Go's %q formatting of runes (strconv.QuoteRune).
fn lexer_quote_rune(r rune) string {
	mut sb := strings.new_builder(8)
	sb.write_u8(`'`)
	write_escaped_rune(mut sb, r, `'`)
	sb.write_u8(`'`)
	return sb.str()
}
