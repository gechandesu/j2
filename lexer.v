module j2

import math
import math.big
import strconv
import strings

enum LexerState {
	template
	variable
	block
	line_statement
}

enum StartMarker {
	variable
	block
	comment
	line_statement
	line_comment
}

enum WhitespaceMode {
	default
	preserve // +
	remove   // -
}

enum BlockSentinel {
	variable
	block
	line_statement
}

struct PendingMarker {
	marker       StartMarker
	length       int
	prefix_start int
}

struct MarkerMatch {
	offset       int
	marker       StartMarker
	length       int
	ws           WhitespaceMode
	prefix_start int // For line markers: offset within match where the actual prefix starts
}

// Step is the result of a single tokenizer step: an optional token, or a
// request to continue the main loop.
struct Step {
	tok     Token
	has_tok bool
	cont    bool
}

fn emit(tok Token) Step {
	return Step{
		tok:     tok
		has_tok: true
	}
}

const step_continue = Step{
	cont: true
}

const step_none = Step{}

fn whitespace_from_byte(b u8) WhitespaceMode {
	return match b {
		`-` { .remove }
		`+` { .preserve }
		else { .default }
	}
}

// Lexer tokenizes Jinja2 template source code.
struct Lexer {
mut:
	source     string // original source (possibly with trailing newline stripped)
	pos        int    // current position in source
	start      int    // start position of current token
	line       u16 = 1 // current line (1-indexed)
	col        u16 // current column (0-indexed at line start)
	start_line u16
	start_col  u16
	syntax     SyntaxConfig
	whitespace WhitespaceConfig
	// State tracking
	stack                   []LexerState
	trim_leading_whitespace bool
	pending_start_marker    ?PendingMarker
	paren_balance           int
}

// new_lexer creates a new Lexer for the given input.
fn new_lexer(input string, syntax_config SyntaxConfig, whitespace WhitespaceConfig) Lexer {
	mut source := input
	// Strip trailing newline if not keeping it (like Rust does)
	if !whitespace.keep_trailing_newline {
		if source.ends_with('\n') {
			source = source[..source.len - 1]
		}
		if source.ends_with('\r') {
			source = source[..source.len - 1]
		}
	}
	return Lexer{
		source:     source
		line:       1
		col:        0
		syntax:     syntax_config
		whitespace: whitespace
		stack:      [LexerState.template]
	}
}

// tokenize returns all tokens from the input.
fn tokenize(input string, syntax_config SyntaxConfig, whitespace WhitespaceConfig) ![]Token {
	mut l := new_lexer(input, syntax_config, whitespace)
	return l.all()
}

// all collects all tokens into a slice.
fn (mut l Lexer) all() ![]Token {
	mut tokens := []Token{}
	for {
		tok := l.next()!
		if tok.typ == .eof {
			break
		}
		tokens << tok
	}
	return tokens
}

// next returns the next token, or a token of type `.eof` at end of input.
fn (mut l Lexer) next() !Token {
	for {
		if l.at_end() {
			// Line statements close at end of file if still open
			if l.current_state() == .line_statement {
				l.pop_state()
				l.mark_start()
				return l.make_token(.block_end, '')
			}
			l.mark_start()
			return l.make_token(.eof, '')
		}
		step := match l.current_state() {
			.template { l.tokenize_root()! }
			.variable { l.tokenize_block_or_var(.variable)! }
			.block { l.tokenize_block_or_var(.block)! }
			.line_statement { l.tokenize_block_or_var(.line_statement)! }
		}
		if step.cont {
			continue
		}
		if step.has_tok {
			return step.tok
		}
	}
	return l.make_token(.eof, '')
}

fn (l &Lexer) current_state() LexerState {
	if l.stack.len == 0 {
		return .template
	}
	return l.stack.last()
}

fn (mut l Lexer) push_state(s LexerState) {
	l.stack << s
}

fn (mut l Lexer) pop_state() {
	if l.stack.len > 0 {
		l.stack.delete_last()
	}
}

// tokenize_root handles template data state.
fn (mut l Lexer) tokenize_root() !Step {
	// Handle pending start marker
	if pm := l.pending_start_marker {
		l.pending_start_marker = none
		return l.handle_start_marker(pm.marker, pm.length, pm.prefix_start)
	}

	// Handle trim leading whitespace from previous block
	if l.trim_leading_whitespace {
		l.trim_leading_whitespace = false
		l.skip_whitespace()
	}

	l.mark_start()

	// Find next start marker
	m := l.find_start_marker() or {
		// No marker found, rest is template data
		if l.pos < l.source.len {
			text := l.advance(l.source.len - l.pos)
			return emit(l.make_token(.template_data, text))
		}
		return step_none
	}

	l.pending_start_marker = PendingMarker{
		marker:       m.marker
		length:       m.length
		prefix_start: m.prefix_start
	}

	// Determine how much template data to emit before the marker
	mut lead := ''
	mut span := Span{}
	match m.ws {
		.default {
			if l.should_lstrip_block(m.marker, l.source[..l.pos + m.offset]) {
				// Strip trailing whitespace from the line
				peeked := l.rest()[..m.offset]
				trimmed := lstrip_block(peeked)
				lead = l.advance(trimmed.len)
				span = l.span() // Span ends here, before the stripped whitespace
				l.advance(peeked.len - trimmed.len)
			} else {
				lead = l.advance(m.offset)
				span = l.span()
			}
		}
		.preserve {
			lead = l.advance(m.offset)
			span = l.span()
		}
		.remove {
			// Trim trailing whitespace before the marker
			peeked := l.rest()[..m.offset]
			trimmed := trim_right_func(peeked, is_space)
			lead = l.advance(trimmed.len)
			span = l.span() // Span ends here, before the stripped whitespace
			l.advance(peeked.len - trimmed.len)
		}
	}

	if lead == '' {
		return step_continue
	}
	return emit(Token{
		typ:   .template_data
		value: lead
		span:  span
	})
}

fn (l &Lexer) find_start_marker() ?MarkerMatch {
	rest := l.rest()
	offset := 0
	if offset >= rest.len {
		return none
	}

	// Find the earliest occurrence of any configured delimiter
	var_idx := index_of(rest, l.syntax.var_start, offset)
	block_idx := index_of(rest, l.syntax.block_start, offset)
	comment_idx := index_of(rest, l.syntax.comment_start, offset)

	// Check for line statement/comment prefix (must be at start of line)
	line_marker := l.find_line_marker(rest, offset)

	// Find the earliest match
	mut best_idx := -1
	mut marker := StartMarker.variable
	mut base_len := 0

	if var_idx >= 0 && (best_idx < 0 || var_idx < best_idx) {
		best_idx = var_idx
		marker = .variable
		base_len = l.syntax.var_start.len
	}
	if block_idx >= 0 && (best_idx < 0 || block_idx < best_idx) {
		best_idx = block_idx
		marker = .block
		base_len = l.syntax.block_start.len
	}
	if comment_idx >= 0 && (best_idx < 0 || comment_idx < best_idx) {
		best_idx = comment_idx
		marker = .comment
		base_len = l.syntax.comment_start.len
	}

	// Check if line marker comes first
	if lm := line_marker {
		if best_idx < 0 || lm.offset <= best_idx {
			return lm
		}
	}

	// If no marker found
	if best_idx < 0 {
		return line_marker
	}

	idx := best_idx

	// Check for whitespace control character
	mut ws := WhitespaceMode.default
	if idx + base_len < rest.len {
		ws = whitespace_from_byte(rest[idx + base_len])
	}

	mut length := base_len
	if ws != .default {
		length++
	}

	return MarkerMatch{
		offset: idx
		marker: marker
		length: length
		ws:     ws
	}
}

fn (l &Lexer) at_line_start(rest string, i int) bool {
	if i == 0 {
		return l.pos == 0 || (l.pos > 0 && l.source[l.pos - 1] == `\n`)
	}
	return rest[i - 1] == `\n`
}

fn (l &Lexer) find_line_marker(rest string, offset int) ?MarkerMatch {
	line_statement_prefix := l.syntax.line_statement_prefix
	line_comment_prefix := l.syntax.line_comment_prefix

	if line_statement_prefix == '' && line_comment_prefix == '' {
		return none
	}

	// Track the best (earliest) match found
	mut best_match := ?MarkerMatch(none)

	// Search for line comment prefix ANYWHERE (not just at line start)
	if line_comment_prefix != '' {
		idx := index_of(rest, line_comment_prefix, offset)
		if idx >= 0 {
			best_match = MarkerMatch{
				offset: idx
				marker: .line_comment
				length: line_comment_prefix.len
				ws:     .default
			}
		}
	}

	// Search for line statement prefix at LINE START only
	if line_statement_prefix != '' {
		mut i := offset
		for i < rest.len {
			if !l.at_line_start(rest, i) {
				// Skip to next newline
				nl_idx := index_of(rest, '\n', i)
				if nl_idx < 0 {
					break
				}
				i = nl_idx + 1
				continue
			}

			// At start of line - skip leading whitespace
			line_start := i
			for i < rest.len && (rest[i] == ` ` || rest[i] == `\t`) {
				i++
			}
			prefix_start := i

			// Check for line statement prefix
			if rest[i..].starts_with(line_statement_prefix) {
				// Compare actual prefix positions, not line start positions
				mut replace := true
				if bm := best_match {
					replace = prefix_start < bm.offset
				}
				if replace {
					best_match = MarkerMatch{
						offset:       line_start
						marker:       .line_statement
						length:       (i - line_start) + line_statement_prefix.len
						ws:           .default
						prefix_start: prefix_start - line_start
					}
				}
				break // Found a line statement match, stop searching
			}
			i++
		}
	}

	// If we found a line comment, check if a line statement comes earlier.
	// When both prefixes match at the same position, the longer one wins.
	if bm := best_match {
		if bm.marker == .line_comment && line_statement_prefix != '' {
			lc_offset := bm.offset
			for i := offset; i <= lc_offset; i++ {
				if !l.at_line_start(rest, i) {
					continue
				}

				// At start of line - skip leading whitespace
				line_start := i
				mut j := i
				for j < rest.len && (rest[j] == ` ` || rest[j] == `\t`) {
					j++
				}
				prefix_start := j

				// Check for line statement prefix
				if j < rest.len && rest[j..].starts_with(line_statement_prefix) {
					if prefix_start < lc_offset {
						best_match = MarkerMatch{
							offset:       line_start
							marker:       .line_statement
							length:       (j - line_start) + line_statement_prefix.len
							ws:           .default
							prefix_start: prefix_start - line_start
						}
						break
					} else if prefix_start == lc_offset
						&& line_comment_prefix.starts_with(line_statement_prefix) {
						// Keep line comment (it's more specific)
						break
					} else if prefix_start == lc_offset {
						// Same position, line statement wins if it's not a prefix of line comment
						best_match = MarkerMatch{
							offset:       line_start
							marker:       .line_statement
							length:       (j - line_start) + line_statement_prefix.len
							ws:           .default
							prefix_start: prefix_start - line_start
						}
						break
					}
				}
			}
		}
	}

	return best_match
}

fn (mut l Lexer) handle_start_marker(marker StartMarker, skip int, prefix_start int) !Step {
	match marker {
		.comment {
			// Find end of comment
			rest := l.rest()[skip..]
			end_idx := index_of(rest, l.syntax.comment_end, 0)
			if end_idx < 0 {
				l.advance(l.rest().len)
				return l.syntax_error('unexpected end of comment')
			}

			// Check for whitespace control before comment end
			mut ws := WhitespaceMode.default
			if end_idx > 0 {
				ws = whitespace_from_byte(rest[end_idx - 1])
			}

			l.advance(skip + end_idx + l.syntax.comment_end.len)
			l.handle_tail_whitespace(ws)
			return step_continue
		}
		.variable {
			l.mark_start()
			l.advance(skip)
			l.push_state(.variable)
			return emit(l.make_token(.variable_start, l.syntax.var_start))
		}
		.block {
			// Check for raw block
			block_content := l.rest()[skip..]
			raw_len, ws_start := l.skip_basic_tag(block_content, 'raw')
			if raw_len > 0 {
				l.advance(skip + raw_len)
				return l.handle_raw_tag(ws_start)
			}

			l.mark_start()
			l.advance(skip)
			l.push_state(.block)
			return emit(l.make_token(.block_start, l.syntax.block_start))
		}
		.line_statement {
			// Skip whitespace before prefix
			l.advance(prefix_start)
			l.mark_start()
			// Skip the prefix itself
			l.advance(skip - prefix_start)
			l.push_state(.line_statement)
			return emit(l.make_token(.block_start, l.syntax.line_statement_prefix))
		}
		.line_comment {
			// Skip everything until end of line including the newline
			rest := l.rest()[skip..]
			nl_idx := index_of(rest, '\n', 0)
			if nl_idx < 0 {
				l.advance(l.rest().len)
			} else {
				l.advance(skip + nl_idx + 1)
			}
			return step_continue
		}
	}
}

fn (mut l Lexer) handle_raw_tag(ws_start WhitespaceMode) !Step {
	l.mark_start()

	// Find {% endraw %}
	rest := l.rest()
	mut ptr := 0

	for {
		block_idx := index_of(rest, l.syntax.block_start, ptr)
		if block_idx < 0 {
			l.advance(rest.len)
			return l.syntax_error('unexpected end of raw block')
		}

		// Position right after {%
		after_block_start := block_idx + l.syntax.block_start.len

		// Check if this is endraw
		remaining := rest[after_block_start..]
		endraw_len, ws_next := l.skip_basic_tag(remaining, 'endraw')
		if endraw_len > 0 {
			// Check for whitespace control right after {% (before endraw)
			mut ws := WhitespaceMode.default
			if after_block_start < rest.len {
				ws = whitespace_from_byte(rest[after_block_start])
			}

			end := block_idx
			mut result := rest[..end]

			// Apply ws_start trimming (after raw tag)
			match ws_start {
				.default {
					if l.whitespace.trim_blocks {
						result = result.trim_string_left('\r')
						result = result.trim_string_left('\n')
					}
				}
				.remove {
					result = trim_left_func(result, is_space)
				}
				.preserve {}
			}

			// Apply ws trimming (before endraw tag)
			match ws {
				.default {
					if l.whitespace.lstrip_blocks {
						result = lstrip_block(result)
					}
				}
				.remove {
					result = trim_right_func(result, is_space)
				}
				.preserve {}
			}

			l.advance(end)
			span := l.span()
			l.advance(l.syntax.block_start.len + endraw_len)
			l.handle_tail_whitespace(ws_next)

			return emit(Token{
				typ:   .template_data
				value: result
				span:  span
			})
		}

		ptr = after_block_start
	}
	return step_none
}

// skip_basic_tag checks if the string starts with a simple tag like "raw" or
// "endraw". Returns the length to skip and the whitespace mode at end.
fn (l &Lexer) skip_basic_tag(s string, name string) (int, WhitespaceMode) {
	mut ptr := s

	// Skip optional whitespace control at start
	if ptr.len > 0 && (ptr[0] == `-` || ptr[0] == `+`) {
		ptr = ptr[1..]
	}

	// Skip whitespace
	ptr = ptr.trim_left(' \t\n\r')

	// Check for name
	if !ptr.starts_with(name) {
		return 0, WhitespaceMode.default
	}
	ptr = ptr[name.len..]

	// After name must be whitespace or end delimiter
	if ptr.len > 0 && is_ident_part(ptr[0]) {
		return 0, WhitespaceMode.default
	}

	// Skip whitespace
	ptr = ptr.trim_left(' \t\n\r')

	// Check for whitespace control before end
	mut ws := WhitespaceMode.default
	if ptr.len > 0 && (ptr[0] == `-` || ptr[0] == `+`) {
		ws = whitespace_from_byte(ptr[0])
		ptr = ptr[1..]
	}

	// Check for block end
	if !ptr.starts_with(l.syntax.block_end) {
		return 0, WhitespaceMode.default
	}
	ptr = ptr[l.syntax.block_end.len..]

	return s.len - ptr.len, ws
}

fn (mut l Lexer) handle_tail_whitespace(ws WhitespaceMode) {
	match ws {
		.preserve {}
		.default {
			l.skip_newline_if_trim_blocks()
		}
		.remove {
			l.trim_leading_whitespace = true
		}
	}
}

fn (mut l Lexer) skip_newline_if_trim_blocks() {
	if l.whitespace.trim_blocks {
		if l.rest().starts_with('\r') {
			l.advance(1)
		}
		if l.rest().starts_with('\n') {
			l.advance(1)
		}
	}
}

fn (l &Lexer) should_lstrip_block(marker StartMarker, prefix_source string) bool {
	// Line statements/comments always lstrip
	if marker == .line_statement || marker == .line_comment {
		return true
	}

	if l.whitespace.lstrip_blocks && marker != .variable {
		// Only strip if we're at the start of a line
		mut prefix := prefix_source
		for prefix != '' {
			c, size := decode_last_rune(prefix)
			if c == `\n` || c == `\r` {
				return true
			} else if !is_space(c) {
				return false
			}
			prefix = prefix[..prefix.len - size]
		}
		// At start of file
		return true
	}
	return false
}

// tokenize_block_or_var handles tokens inside {% %} or {{ }}.
fn (mut l Lexer) tokenize_block_or_var(sentinel BlockSentinel) !Step {
	// For line statements, check for end of line first (before skipping whitespace)
	if sentinel == .line_statement && l.paren_balance == 0 {
		rest := l.rest()
		// Skip horizontal whitespace only
		skip_len := rest.len - trim_left_func(rest, is_horizontal_space).len

		// Check for newline or end of input
		if skip_len < rest.len && (rest[skip_len] == `\n` || rest[skip_len] == `\r`) {
			l.mark_start()
			l.advance(skip_len)
			// Advance past the newline(s)
			if l.rest() != '' && l.rest()[0] == `\r` {
				l.advance(1)
			}
			if l.rest() != '' && l.rest()[0] == `\n` {
				l.advance(1)
			}
			tok := l.make_token(.block_end, '\n')
			l.pop_state()
			return emit(tok)
		} else if skip_len >= rest.len {
			// End of input
			l.mark_start()
			l.advance(skip_len)
			tok := l.make_token(.block_end, '')
			l.pop_state()
			return emit(tok)
		}
	}

	// Skip whitespace inside blocks
	l.skip_whitespace_chars()

	if l.at_end() {
		return step_none
	}

	l.mark_start()
	rest := l.rest()

	// Check for block/variable end with optional whitespace control
	if l.paren_balance == 0 {
		match sentinel {
			.block {
				// Check for -/+ %} or %}
				if rest.len > 0 && (rest[0] == `-` || rest[0] == `+`)
					&& rest[1..].starts_with(l.syntax.block_end) {
					was_minus := rest[0] == `-`
					l.pop_state()
					l.advance(1 + l.syntax.block_end.len)
					tok := l.make_token(.block_end, rest[0].ascii_str() + l.syntax.block_end)
					if was_minus {
						l.trim_leading_whitespace = true
					}
					return emit(tok)
				}
				if rest.starts_with(l.syntax.block_end) {
					l.pop_state()
					l.advance(l.syntax.block_end.len)
					tok := l.make_token(.block_end, l.syntax.block_end)
					l.skip_newline_if_trim_blocks()
					return emit(tok)
				}
			}
			.variable {
				// Check for -/+ }} or }}
				if rest.len > 0 && (rest[0] == `-` || rest[0] == `+`)
					&& rest[1..].starts_with(l.syntax.var_end) {
					was_minus := rest[0] == `-`
					l.pop_state()
					l.advance(1 + l.syntax.var_end.len)
					if was_minus {
						l.trim_leading_whitespace = true
					}
					return emit(l.make_token(.variable_end, '-' + l.syntax.var_end))
				}
				if rest.starts_with(l.syntax.var_end) {
					l.pop_state()
					l.advance(l.syntax.var_end.len)
					return emit(l.make_token(.variable_end, l.syntax.var_end))
				}
			}
			.line_statement {}
		}
	}

	// Two-character operators
	if rest.len >= 2 {
		op2 := rest[..2]
		typ2 := match op2 {
			'//' { TokenType.floor_div }
			'**' { TokenType.pow }
			'==' { TokenType.eq }
			'!=' { TokenType.ne }
			'>=' { TokenType.ge }
			'<=' { TokenType.le }
			else { TokenType.eof }
		}
		if typ2 != .eof {
			l.advance(2)
			return emit(l.make_token(typ2, op2))
		}
	}

	// Single character operators
	ch := rest[0]
	typ1 := match ch {
		`+` { TokenType.plus }
		`-` { TokenType.minus }
		`*` { TokenType.mul }
		`/` { TokenType.div }
		`%` { TokenType.mod }
		`~` { TokenType.tilde }
		`<` { TokenType.lt }
		`>` { TokenType.gt }
		`=` { TokenType.assign }
		`.` { TokenType.dot }
		`,` { TokenType.comma }
		`:` { TokenType.colon }
		`|` { TokenType.pipe }
		`(` { TokenType.paren_open }
		`)` { TokenType.paren_close }
		`[` { TokenType.bracket_open }
		`]` { TokenType.bracket_close }
		`{` { TokenType.brace_open }
		`}` { TokenType.brace_close }
		else { TokenType.eof }
	}
	if typ1 != .eof {
		match typ1 {
			.paren_open, .bracket_open, .brace_open { l.paren_balance++ }
			.paren_close, .bracket_close, .brace_close { l.paren_balance-- }
			else {}
		}
		l.advance(1)
		return emit(l.make_token(typ1, ch.ascii_str()))
	}

	if ch == `"` || ch == `'` {
		return l.lex_string(ch)
	}

	// Numbers
	if is_digit(ch) {
		return l.lex_number()
	}

	// Identifiers
	if is_ident_start(ch) {
		return l.lex_ident()
	}

	r, _ := decode_rune(rest, 0)
	return l.syntax_error('unexpected character ${lexer_quote_rune(r)}')
}

// lex_string lexes a string literal.
fn (mut l Lexer) lex_string(quote_char u8) !Step {
	l.advance(1) // skip opening quote

	mut sb := strings.new_builder(16)

	for !l.at_end() {
		ch := l.rest()[0]
		if ch == quote_char {
			l.advance(1)
			return emit(l.make_token(.string, sb.str()))
		}
		if ch == `\\` {
			l.advance(1)
			if l.at_end() {
				return l.syntax_error('unexpected end of string')
			}
			escaped := l.rest()[0]
			l.advance(1)
			match escaped {
				`n` {
					sb.write_u8(`\n`)
				}
				`t` {
					sb.write_u8(`\t`)
				}
				`r` {
					sb.write_u8(`\r`)
				}
				`\\` {
					sb.write_u8(`\\`)
				}
				`'` {
					sb.write_u8(`'`)
				}
				`"` {
					sb.write_u8(`"`)
				}
				`0`, `1`, `2`, `3`, `4`, `5`, `6`, `7` {
					// Octal escape \NNN (up to 3 octal digits total)
					mut val := u32(escaped - `0`)
					for _ in 0 .. 2 {
						if l.at_end() {
							break
						}
						next := l.rest()[0]
						if next < `0` || next > `7` {
							break
						}
						val = val * 8 + u32(next - `0`)
						l.advance(1)
					}
					if val > 255 {
						return l.syntax_error('bad string escape')
					}
					sb.write_u8(u8(val))
				}
				`x` {
					// Hex escape \xNN
					if l.rest().len < 2 {
						return l.syntax_error('invalid hex escape')
					}
					val := parse_hex(l.rest()[..2]) or {
						return l.syntax_error('invalid hex escape')
					}
					sb.write_u8(u8(val))
					l.advance(2)
				}
				`u` {
					// Unicode escape \uNNNN (4 hex digits)
					if l.rest().len < 4 {
						return l.syntax_error('invalid unicode escape')
					}
					val := parse_hex(l.rest()[..4]) or {
						return l.syntax_error('invalid unicode escape')
					}
					encode_rune(mut sb, rune(val))
					l.advance(4)
				}
				`U` {
					// Unicode escape \UNNNNNNNN (8 hex digits)
					if l.rest().len < 8 {
						return l.syntax_error('invalid unicode escape')
					}
					val := parse_hex(l.rest()[..8]) or {
						return l.syntax_error('invalid unicode escape')
					}
					encode_rune(mut sb, rune(val))
					l.advance(8)
				}
				else {
					// Unknown escape, keep both characters
					sb.write_u8(`\\`)
					sb.write_u8(escaped)
				}
			}
		} else {
			sb.write_u8(ch)
			l.advance(1)
		}
	}

	return l.syntax_error('unexpected end of string')
}

enum NumState {
	radix_int // after 0x, 0b, 0o
	int
	fraction // after .
	exponent // after e/E
	exp_sign // after e+/e-
}

// lex_number lexes an integer or float literal, including hex, octal,
// binary, and underscores.
fn (mut l Lexer) lex_number() !Step {
	rest := l.rest()

	// Determine radix
	mut radix := 10
	mut prefix_len := 0

	if rest.len >= 2 {
		match rest[..2] {
			'0b', '0B' {
				radix = 2
				prefix_len = 2
			}
			'0o', '0O' {
				radix = 8
				prefix_len = 2
			}
			'0x', '0X' {
				radix = 16
				prefix_len = 2
			}
			else {}
		}
	}

	mut state := if radix == 10 { NumState.int } else { NumState.radix_int }
	mut num_len := prefix_len
	mut has_underscore := false

	for i := prefix_len; i < rest.len; i++ {
		c := rest[i]
		mut accepted := true
		match state {
			.radix_int {
				if is_digit_for_radix(c, radix) {
					num_len++
				} else if c == `_` {
					has_underscore = true
					num_len++
				} else {
					accepted = false
				}
			}
			.int {
				if is_digit(c) {
					num_len++
				} else if c == `_` {
					has_underscore = true
					num_len++
				} else if c == `.` && i + 1 < rest.len && is_digit(rest[i + 1]) {
					state = .fraction
					num_len++
				} else if c == `e` || c == `E` {
					state = .exponent
					num_len++
				} else {
					accepted = false
				}
			}
			.fraction {
				if is_digit(c) {
					num_len++
				} else if c == `_` {
					has_underscore = true
					num_len++
				} else if c == `e` || c == `E` {
					state = .exponent
					num_len++
				} else {
					accepted = false
				}
			}
			.exponent {
				if c == `+` || c == `-` {
					state = .exp_sign
					num_len++
				} else if is_digit(c) {
					state = .exp_sign
					num_len++
				} else if c == `_` {
					has_underscore = true
					state = .exp_sign
					num_len++
				} else {
					accepted = false
				}
			}
			.exp_sign {
				if is_digit(c) {
					num_len++
				} else if c == `_` {
					has_underscore = true
					num_len++
				} else {
					accepted = false
				}
			}
		}
		if !accepted {
			break
		}
	}

	is_float := state == .fraction || state == .exponent || state == .exp_sign

	num_str := rest[..num_len]
	l.advance(num_len)

	// Check for trailing underscore
	if has_underscore && num_str.ends_with('_') {
		return l.syntax_error("'_' may not occur at end of number")
	}

	// Remove underscores for parsing
	clean_num := if has_underscore { num_str.replace('_', '') } else { num_str }

	// Strip prefix for parsing non-decimal
	parse_str := if prefix_len > 0 { clean_num[prefix_len..] } else { clean_num }

	if is_float {
		float_val := parse_float(clean_num) or { return l.syntax_error('invalid float') }
		return emit(l.make_token(.float, lexer_format_float(float_val)))
	}

	// Try parsing as integer
	if value := parse_uint_radix(parse_str, radix) {
		return emit(l.make_token(.integer, value.str()))
	}

	// Number too large for u64, emit as Int128 if within u128
	big_val := parse_big_radix(parse_str, radix) or {
		return l.syntax_error('invalid integer (too large)')
	}
	if big_val.bit_len() > 128 {
		return l.syntax_error('invalid integer (too large)')
	}
	return emit(l.make_token(.int128, if radix != 10 { big_val.str() } else { parse_str }))
}

fn is_digit_for_radix(c u8, radix int) bool {
	return match radix {
		2 { c == `0` || c == `1` }
		8 { c >= `0` && c <= `7` }
		10 { is_digit(c) }
		16 { is_digit(c) || (c >= `a` && c <= `f`) || (c >= `A` && c <= `F`) }
		else { false }
	}
}

fn digit_value(c u8) int {
	if c >= `0` && c <= `9` {
		return int(c - `0`)
	}
	if c >= `a` && c <= `z` {
		return int(c - `a`) + 10
	}
	if c >= `A` && c <= `Z` {
		return int(c - `A`) + 10
	}
	return 99
}

fn parse_hex(s string) ?u32 {
	mut val := u32(0)
	for c in s {
		d := digit_value(c)
		if d >= 16 {
			return none
		}
		val = val * 16 + u32(d)
	}
	return val
}

fn parse_uint_radix(s string, radix int) ?u64 {
	if s.len == 0 {
		return none
	}
	max := u64(0xffffffffffffffff)
	mut val := u64(0)
	for c in s {
		d := digit_value(c)
		if d >= radix {
			return none
		}
		if val > (max - u64(d)) / u64(radix) {
			return none
		}
		val = val * u64(radix) + u64(d)
	}
	return val
}

fn parse_big_radix(s string, radix int) ?big.Integer {
	if s.len == 0 {
		return none
	}
	big_radix := big.integer_from_int(radix)
	mut val := big.zero_int
	for c in s {
		d := digit_value(c)
		if d >= radix {
			return none
		}
		val = val * big_radix + big.integer_from_int(d)
	}
	return val
}

fn parse_float(s string) ?f64 {
	// The scanner guarantees mantissa digits; only the exponent may be empty.
	idx := s.index_any('eE')
	if idx >= 0 {
		mut exp := s[idx + 1..]
		if exp.starts_with('+') || exp.starts_with('-') {
			exp = exp[1..]
		}
		if exp.len == 0 {
			return none
		}
	}
	val := strconv.atof64(s) or { return none }
	if math.is_inf(val, 0) {
		return none
	}
	return val
}

// lexer_format_float formats a float like Go's strconv.FormatFloat(v, 'f', -1, 64),
// always including a decimal point.
fn lexer_format_float(val f64) string {
	sci := strconv.ftoa_64(val)
	mut neg := false
	mut body := sci
	if body.starts_with('-') {
		neg = true
		body = body[1..]
	}
	mantissa, exp_str := body.split_once('e') or { body, '0' }
	digits := mantissa.replace('.', '')
	exp := exp_str.int()
	// value = 0.digits * 10^(exp + 1)
	point := exp + 1
	mut out := ''
	if point <= 0 {
		out = '0.' + '0'.repeat(-point) + digits
	} else if point >= digits.len {
		out = digits + '0'.repeat(point - digits.len)
	} else {
		out = digits[..point] + '.' + digits[point..]
	}
	if out.contains('.') {
		out = out.trim_right('0')
		if out.ends_with('.') {
			out = out[..out.len - 1]
		}
	}
	if !out.contains('.') {
		out += '.0'
	}
	if neg {
		out = '-' + out
	}
	return out
}

// lex_ident lexes an identifier.
fn (mut l Lexer) lex_ident() !Step {
	rest := l.rest()
	mut end := 0
	for i in 0 .. rest.len {
		if !is_ident_part(rest[i]) {
			break
		}
		end = i + 1
	}
	value := rest[..end]
	l.advance(end)
	return emit(l.make_token(.ident, value))
}

// Helper methods

fn (l &Lexer) at_end() bool {
	return l.pos >= l.source.len
}

fn (l &Lexer) rest() string {
	if l.pos >= l.source.len {
		return ''
	}
	return l.source[l.pos..]
}

fn (mut l Lexer) advance(n int) string {
	if n <= 0 {
		return ''
	}
	start := l.pos
	mut end := l.pos + n
	if end > l.source.len {
		end = l.source.len
	}

	skipped := l.source[start..end]
	mut i := 0
	for i < skipped.len {
		c, size := decode_rune(skipped, i)
		i += size
		if c == `\n` {
			l.line++
			l.col = 0
		} else if l.col < 65535 {
			l.col++
		}
	}
	l.pos = end
	return skipped
}

fn (mut l Lexer) mark_start() {
	l.start = l.pos
	l.start_line = l.line
	l.start_col = l.col
}

fn (l &Lexer) span() Span {
	return Span{
		start_line:   l.start_line
		start_col:    l.start_col
		start_offset: u32(l.start)
		end_line:     l.line
		end_col:      l.col
		end_offset:   u32(l.pos)
	}
}

fn (l &Lexer) make_token(typ TokenType, value string) Token {
	return Token{
		typ:   typ
		value: value
		span:  l.span()
	}
}

fn (mut l Lexer) skip_whitespace() {
	rest := l.rest()
	l.advance(rest.len - trim_left_func(rest, is_space).len)
}

fn (mut l Lexer) skip_whitespace_chars() {
	for !l.at_end() {
		c := l.rest()[0]
		if c == ` ` || c == `\t` || c == `\n` || c == `\r` {
			l.advance(1)
		} else {
			break
		}
	}
}

fn (l &Lexer) syntax_error(msg string) IError {
	return new_error(.syntax, msg).with_span(Span{
		start_line:   l.line
		start_col:    l.col
		start_offset: u32(l.pos)
		end_line:     l.line
		end_col:      l.col
		end_offset:   u32(l.pos)
	})
}

fn lstrip_block(s string) string {
	// Trim trailing whitespace (but not newlines) from the end
	trimmed := trim_right_func(s, is_horizontal_space)
	// Only strip if what remains ends with a newline or is empty
	if trimmed == '' || trimmed.ends_with('\n') {
		return trimmed
	}
	return s
}

fn index_of(s string, sub string, from int) int {
	if from > s.len {
		return -1
	}
	if sub == '' {
		return from
	}
	idx := s[from..].index(sub) or { return -1 }
	return idx + from
}

fn is_digit(ch u8) bool {
	return ch >= `0` && ch <= `9`
}

fn is_ident_start(ch u8) bool {
	return (ch >= `a` && ch <= `z`) || (ch >= `A` && ch <= `Z`) || ch == `_`
}

fn is_ident_part(ch u8) bool {
	return is_ident_start(ch) || is_digit(ch)
}
