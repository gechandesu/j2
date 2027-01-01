// Package lexer provides tokenization for Jinja2 templates.
module j2

// TokenType represents the type of a token.
enum TokenType {
	// Template data (raw text between tags)
	template_data
	// Delimiters
	variable_start // {{
	variable_end   // }}
	block_start    // {%
	block_end      // %}
	comment_start  // {#
	comment_end    // #}
	// Literals
	ident   // identifier
	string  // "string" or 'string'
	integer // 123 (fits in u64)
	int128  // big integers (> u64)
	float   // 123.45
	// Operators
	plus      // +
	minus     // -
	mul       // *
	div       // /
	floor_div // //
	mod       // %
	pow       // **
	tilde     // ~
	// Comparison
	eq // ==
	ne // !=
	lt // <
	le // <=
	gt // >
	ge // >=
	// Assignment
	assign // =
	// Punctuation
	dot           // .
	comma         // ,
	colon         // :
	pipe          // |
	paren_open    // (
	paren_close   // )
	bracket_open  // [
	bracket_close // ]
	brace_open    // {
	brace_close   // }
	// Keywords (detected from identifiers)
	kw_true
	kw_false
	kw_none
	kw_and
	kw_or
	kw_not
	kw_in
	kw_is
	kw_if
	kw_else
	kw_elif
	kw_endif
	kw_for
	kw_endfor
	kw_block
	kw_endblock
	kw_extends
	kw_include
	kw_import
	kw_from
	kw_as
	kw_with
	kw_endwith
	kw_set
	kw_endset
	kw_macro
	kw_endmacro
	kw_call
	kw_endcall
	kw_filter
	kw_endfilter
	kw_raw
	kw_endraw
	kw_autoescape
	kw_endautoescape
	kw_do
	kw_continue
	kw_break
	kw_recursive
	kw_ignore_missing
	// Special
	eof
	error_token
}

// Span represents a location range in source code.
// Token represents a single token from the lexer.
struct Token {
pub:
	typ   TokenType
	value string // The token value (for idents, strings, numbers, template data)
	span  Span   // Source location
}

// str returns the snapshot name of the token type.
fn (t TokenType) str() string {
	return match t {
		.template_data { 'TemplateData' }
		.variable_start { 'VariableStart' }
		.variable_end { 'VariableEnd' }
		.block_start { 'BlockStart' }
		.block_end { 'BlockEnd' }
		.comment_start { 'CommentStart' }
		.comment_end { 'CommentEnd' }
		.ident { 'Ident' }
		.string { 'String' }
		.integer { 'Int' }
		.int128 { 'Int128' }
		.float { 'Float' }
		.plus { 'Plus' }
		.minus { 'Minus' }
		.mul { 'Mul' }
		.div { 'Div' }
		.floor_div { 'FloorDiv' }
		.mod { 'Mod' }
		.pow { 'Pow' }
		.tilde { 'Tilde' }
		.eq { 'Eq' }
		.ne { 'Ne' }
		.lt { 'Lt' }
		.le { 'Le' }
		.gt { 'Gt' }
		.ge { 'Ge' }
		.assign { 'Assign' }
		.dot { 'Dot' }
		.comma { 'Comma' }
		.colon { 'Colon' }
		.pipe { 'Pipe' }
		.paren_open { 'ParenOpen' }
		.paren_close { 'ParenClose' }
		.bracket_open { 'BracketOpen' }
		.bracket_close { 'BracketClose' }
		.brace_open { 'BraceOpen' }
		.brace_close { 'BraceClose' }
		.kw_true { 'True' }
		.kw_false { 'False' }
		.kw_none { 'None' }
		.kw_and { 'And' }
		.kw_or { 'Or' }
		.kw_not { 'Not' }
		.kw_in { 'In' }
		.kw_is { 'Is' }
		.kw_if { 'If' }
		.kw_else { 'Else' }
		.kw_elif { 'Elif' }
		.kw_endif { 'Endif' }
		.kw_for { 'For' }
		.kw_endfor { 'Endfor' }
		.kw_block { 'Block' }
		.kw_endblock { 'Endblock' }
		.kw_extends { 'Extends' }
		.kw_include { 'Include' }
		.kw_import { 'Import' }
		.kw_from { 'From' }
		.kw_as { 'As' }
		.kw_with { 'With' }
		.kw_endwith { 'Endwith' }
		.kw_set { 'Set' }
		.kw_endset { 'Endset' }
		.kw_macro { 'Macro' }
		.kw_endmacro { 'Endmacro' }
		.kw_call { 'Call' }
		.kw_endcall { 'Endcall' }
		.kw_filter { 'Filter' }
		.kw_endfilter { 'Endfilter' }
		.kw_raw { 'Raw' }
		.kw_endraw { 'Endraw' }
		.kw_autoescape { 'Autoescape' }
		.kw_endautoescape { 'Endautoescape' }
		.kw_do { 'Do' }
		.kw_continue { 'Continue' }
		.kw_break { 'Break' }
		.kw_recursive { 'Recursive' }
		.kw_ignore_missing { 'IgnoreMissing' }
		.eof { 'EOF' }
		.error_token { 'Error' }
	}
}

// str returns a debug representation of the token.
fn (t Token) str() string {
	return '${t.typ}(${lexer_quote(t.value)})'
}

// format_for_snapshot formats a token the way Insta snapshots expect.
fn (t Token) format_for_snapshot(source string) string {
	token_source := source[int(t.span.start_offset)..int(t.span.end_offset)]
	// Rust uses Str/Int, not String/Integer
	return match t.typ {
		.template_data {
			'TemplateData(${lexer_quote(t.value)})\n  ${lexer_quote(token_source)}'
		}
		.ident {
			'Ident(${lexer_quote(t.value)})\n  ${lexer_quote(token_source)}'
		}
		.string {
			if token_source.contains('\\') {
				'String(${lexer_quote(t.value)})\n  ${lexer_quote(token_source)}'
			} else {
				'Str(${lexer_quote(t.value)})\n  ${lexer_quote(token_source)}'
			}
		}
		.integer {
			'Int(${t.value})\n  ${lexer_quote(token_source)}'
		}
		.int128 {
			'Int128(${t.value})\n  ${lexer_quote(token_source)}'
		}
		.float {
			'Float(${t.value})\n  ${lexer_quote(token_source)}'
		}
		else {
			'${t.typ}\n  ${lexer_quote(token_source)}'
		}
	}
}
