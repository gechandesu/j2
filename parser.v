module j2

const parser_max_recursion = 150

struct ParseError {
pub:
	kind   string
	detail string
	name   string
	line   u16
}

fn (e ParseError) msg() string { return '${e.kind}: ${e.detail} (line ${e.line})' }

fn (e ParseError) code() int { return 0 }

struct Result {
pub:
	template ?TemplateNode
	err      ?ParseError
}

struct Parser {
	tokens []Token
mut:
	pos       int
	filename  string
	in_macro  bool
	in_loop   bool
	blocks    map[string]bool
	depth     int
	last_span Span
}

struct IdentSpan {
	name string
	span Span
}

fn parse(source string, filename string, syntax_config SyntaxConfig, whitespace_config WhitespaceConfig) !TemplateNode {
	tokens := tokenize(source, syntax_config, whitespace_config) or {
		return ParseError{ kind: 'SyntaxError', detail: err.msg(), name: filename, line: 1 }
	}
	mut p := Parser{ tokens: tokens, filename: filename, blocks: map[string]bool{} }
	return p.parse_template()
}

fn (mut p Parser) parse_template() !TemplateNode {
	start := Span{}
	children := p.subparse('')!
	return TemplateNode{ children: children, span_: p.expand_span(start) }
}

fn (p &Parser) current() ?Token {
	if p.pos >= p.tokens.len { return none }
	return p.tokens[p.pos]
}

fn (mut p Parser) advance() ?Token {
	if p.pos >= p.tokens.len { return none }
	tok := p.tokens[p.pos]
	p.last_span = tok.span
	p.pos++
	return tok
}

fn (p &Parser) current_span() Span {
	if tok := p.current() { return tok.span }
	return p.last_span
}

fn (p &Parser) expand_span(start Span) Span {
	return Span{
		start_line:   start.start_line
		start_col:    start.start_col
		start_offset: start.start_offset
		end_line:     p.last_span.end_line
		end_col:      p.last_span.end_col
		end_offset:   p.last_span.end_offset
	}
}

fn (p &Parser) syntax_error(detail string) ParseError {
	return ParseError{ kind: 'SyntaxError', detail: detail, name: p.filename, line: p.current_span().start_line }
}

fn (p &Parser) unexpected(got string, expected string) ParseError {
	return p.syntax_error('unexpected ${got}, expected ${expected}')
}

fn token_description(tok Token) string {
	return match tok.typ {
		.ident { 'identifier' }
		.string { 'string' }
		.integer, .int128 { 'integer' }
		.float { 'float' }
		.block_end { 'end of block' }
		.variable_end { 'end of variable block' }
		else { '`${tok.value}`' }
	}
}

fn (mut p Parser) expect(typ TokenType, expected string) !Token {
	tok := p.advance() or { return p.syntax_error('unexpected end of input, expected ${expected}') }
	if tok.typ != typ { return p.unexpected(token_description(tok), expected) }
	return tok
}

fn (mut p Parser) expect_ident(expected string) !IdentSpan {
	tok := p.advance() or { return p.syntax_error('unexpected end of input, expected ${expected}') }
	if tok.typ != .ident { return p.unexpected(token_description(tok), expected) }
	return IdentSpan{ name: tok.value, span: tok.span }
}

fn is_keyword(tok Token, keyword string) bool {
	if tok.typ == .ident { return tok.value == keyword }
	return tok.typ.str().to_lower() == keyword
}

fn (mut p Parser) expect_keyword(keyword string, expected string) ! {
	tok := p.advance() or { return p.syntax_error('unexpected end of input, expected ${expected}') }
	if !is_keyword(tok, keyword) { return p.unexpected(token_description(tok), expected) }
}

fn (mut p Parser) skip(typ TokenType) bool {
	if tok := p.current() {
		if tok.typ == typ {
			p.advance()
			return true
		}
	}
	return false
}

fn (mut p Parser) skip_keyword(keyword string) bool {
	if tok := p.current() {
		if is_keyword(tok, keyword) {
			p.advance()
			return true
		}
	}
	return false
}

fn (p &Parser) matches(typ TokenType) bool {
	return if tok := p.current() { tok.typ == typ } else { false }
}

fn (p &Parser) matches_keyword(keyword string) bool {
	return if tok := p.current() { is_keyword(tok, keyword) } else { false }
}

fn (p &Parser) matches_any(types []TokenType) bool {
	if tok := p.current() { return tok.typ in types }
	return false
}

fn (mut p Parser) parse_expr() !Expr {
	p.depth++
	if p.depth > parser_max_recursion {
		return p.syntax_error('template exceeds maximum recursion limits')
	}
	defer { p.depth-- }
	return p.parse_if_expr()
}

fn (mut p Parser) parse_expr_no_if() !Expr { return p.parse_or() }

fn (mut p Parser) parse_if_expr() !Expr {
	mut span := p.last_span
	mut expr := p.parse_or()!
	for p.skip_keyword('if') {
		test := p.parse_or()!
		mut false_expr := ?Expr(none)
		if p.skip_keyword('else') { false_expr = ?Expr(p.parse_if_expr()!) }
		expr = IfExpr{ test_expr: test, true_expr: expr, false_expr: false_expr, span_: p.expand_span(span) }
		span = p.last_span
	}
	return expr
}

fn (mut p Parser) parse_or() !Expr {
	span := p.current_span()
	mut left := p.parse_and()!
	for p.skip_keyword('or') {
		left = BinOp{ op: .sc_or, left: left, right: p.parse_and()!, span_: p.expand_span(span) }
	}
	return left
}

fn (mut p Parser) parse_and() !Expr {
	span := p.current_span()
	mut left := p.parse_not()!
	for p.skip_keyword('and') {
		left = BinOp{ op: .sc_and, left: left, right: p.parse_not()!, span_: p.expand_span(span) }
	}
	return left
}

fn (mut p Parser) parse_not() !Expr {
	span := p.current_span()
	if p.skip_keyword('not') {
		return UnaryOp{ op: .not, expr: p.parse_not()!, span_: p.expand_span(span) }
	}
	return p.parse_compare()
}

fn compare_binop(op CompareOpKind) BinOpKind {
	return match op {
		.eq { .eq }
		.ne { .ne }
		.lt { .lt }
		.lte { .lte }
		.gt { .gt }
		.gte { .gte }
		else { .in_ }
	}
}

fn (mut p Parser) parse_compare() !Expr {
	span := p.last_span
	mut expr := p.parse_math1()!
	mut ops := []CompareOp{}
	for {
		tok := p.current() or { break }
		mut op := CompareOpKind.eq
		mut found := true
		mut not_in := false
		match tok.typ {
			.eq { op = .eq }
			.ne { op = .ne }
			.lt { op = .lt }
			.le { op = .lte }
			.gt { op = .gt }
			.ge { op = .gte }
			else {
				if is_keyword(tok, 'in') {
					op = .in_
				} else if is_keyword(tok, 'not') {
					p.advance()
					p.expect_keyword('in', 'in')!
					op = .not_in
					not_in = true
				} else {
					found = false
				}
			}
		}
		if !found { break }
		if !not_in { p.advance() }
		ops << CompareOp{ op: op, expr: p.parse_math1()! }
	}
	if ops.len == 0 { return expr }
	if ops.len == 1 {
		result := BinOp{ op: compare_binop(ops[0].op), left: expr, right: ops[0].expr, span_: p.expand_span(span) }
		return if ops[0].op == .not_in {
			UnaryOp{ op: .not, expr: result, span_: p.expand_span(span) }
		} else {
			result
		}
	}
	return Compare{ expr: expr, ops: ops, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_math1() !Expr {
	span := p.current_span()
	mut left := p.parse_concat()!
	for {
		op := if p.skip(.plus) {
			BinOpKind.add
		} else if p.skip(.minus) {
			BinOpKind.sub
		} else {
			break
		}
		left = BinOp{ op: op, left: left, right: p.parse_concat()!, span_: p.expand_span(span) }
	}
	return left
}

fn (mut p Parser) parse_concat() !Expr {
	span := p.current_span()
	mut left := p.parse_math2()!
	for p.skip(.tilde) {
		left = BinOp{ op: .concat, left: left, right: p.parse_math2()!, span_: p.expand_span(span) }
	}
	return left
}

fn (mut p Parser) parse_math2() !Expr {
	span := p.current_span()
	mut left := p.parse_pow()!
	for {
		op := if p.skip(.mul) {
			BinOpKind.mul
		} else if p.skip(.div) {
			BinOpKind.div
		} else if p.skip(.floor_div) {
			BinOpKind.floor_div
		} else if p.skip(.mod) {
			BinOpKind.rem
		} else {
			break
		}
		left = BinOp{ op: op, left: left, right: p.parse_pow()!, span_: p.expand_span(span) }
	}
	return left
}

fn (mut p Parser) parse_pow() !Expr {
	span := p.current_span()
	mut left := p.parse_unary()!
	for p.skip(.pow) {
		left = BinOp{ op: .pow, left: left, right: p.parse_unary()!, span_: p.expand_span(span) }
	}
	return left
}

fn (mut p Parser) parse_unary() !Expr {
	mut span := p.current_span()
	mut expr := p.parse_unary_only()!
	expr = p.parse_postfix(mut expr, mut span)!
	return p.parse_filter_expr(mut expr)
}

fn (mut p Parser) parse_unary_only() !Expr {
	span := p.current_span()
	if p.skip(.minus) {
		mut operand_span := p.current_span()
		mut expr := p.parse_unary_only()!
		expr = p.parse_postfix(mut expr, mut operand_span)!
		return UnaryOp{ op: .neg, expr: expr, span_: p.expand_span(span) }
	}
	return p.parse_primary()
}

fn (mut p Parser) parse_postfix(mut expr Expr, mut span Span) !Expr {
	for {
		next_span := p.current_span()
		if p.skip(.dot) {
			tok := p.advance() or { return p.syntax_error('unexpected end of input, expected identifier or integer') }
			if tok.typ == .ident {
				expr = GetAttr{ expr: expr, name: tok.value, span_: p.expand_span(span) }
			} else if tok.typ == .integer || tok.typ == .int128 {
				expr = GetItem{ expr: expr, subscript_expr: constant_int(tok), span_: p.expand_span(span) }
			} else {
				return p.unexpected(token_description(tok), 'identifier or integer')
			}
		} else if p.skip(.bracket_open) {
			mut start := ?Expr(none)
			mut stop := ?Expr(none)
			mut step := ?Expr(none)
			mut slice := false
			if !p.matches(.colon) { start = ?Expr(p.parse_expr()!) }
			if p.skip(.colon) {
				slice = true
				if !p.matches_any([TokenType.bracket_close, .colon]) {
					stop = ?Expr(p.parse_expr()!)
				}
				if p.skip(.colon) && !p.matches(.bracket_close) { step = ?Expr(p.parse_expr()!) }
			}
			p.expect(.bracket_close, '`]`')!
			if slice {
				expr = Slice{ expr: expr, start: start, stop: stop, step: step, span_: p.expand_span(span) }
			} else {
				item := start or { return p.syntax_error('empty subscript') }
				expr = GetItem{ expr: expr, subscript_expr: item, span_: p.expand_span(span) }
			}
		} else if p.matches(.paren_open) {
			expr = Call{ expr: expr, args: p.parse_args()!, span_: p.expand_span(span) }
		} else {
			return expr
		}
		span = next_span
	}
	return expr
}

fn constant_int(tok Token) Const {
	return Const{ kind: if tok.typ == .int128 { .big } else { .int_ }, int_value: tok.value.i64(), big_value: tok.value, span_: tok.span }
}

fn (mut p Parser) parse_filter_expr(mut expr Expr) !Expr {
	for {
		if p.skip(.pipe) {
			ident := p.expect_ident('identifier')!
			name, span := ident.name, ident.span
			args := if p.matches(.paren_open) { p.parse_args()! } else { []CallArg{} }
			expr = Filter{ name: name, expr: ?Expr(expr), args: args, span_: p.expand_span(span) }
		} else if p.matches_keyword('is') {
			p.advance()
			negated := p.skip_keyword('not')
			ident := p.expect_ident('identifier')!
			name, span := ident.name, ident.span
			mut args := []CallArg{}
			if p.matches(.paren_open) {
				args = p.parse_args()!
			} else if tok := p.current() {
				if tok.typ in [.ident, .string, .integer, .int128, .float, .plus, .minus,
					.bracket_open, .brace_open] && !p.matches_keyword('and') && !p.matches_keyword('or') && !p.matches_keyword('else') && !p.matches_keyword('is') {
					mut arg_span := p.current_span()
					mut arg := p.parse_unary_only()!
					arg = p.parse_postfix(mut arg, mut arg_span)!
					args << CallArg{ kind: .pos, value: arg }
				}
			}
			mut result := Expr(Test{ name: name, expr: expr, args: args, span_: p.expand_span(span) })
			if negated { result = UnaryOp{ op: .not, expr: result, span_: p.expand_span(span) } }
			expr = result
		} else {
			return expr
		}
	}
	return expr
}

fn (mut p Parser) parse_args() ![]CallArg {
	mut args := []CallArg{}
	mut has_kwargs := false
	p.expect(.paren_open, '`(`')!
	for {
		if p.skip(.paren_close) { break }
		if args.len > 0 || has_kwargs {
			p.expect(.comma, '`,`')!
			if p.skip(.paren_close) { break }
		}
		mut kind := CallArgKind.pos
		if p.skip(.pow) {
			kind = .kwarg_splat
		} else if p.skip(.mul) {
			kind = .pos_splat
		}
		expr := p.parse_expr()!
		if kind == .pos {
			match expr {
				Var {
					if p.skip(.assign) {
						has_kwargs = true
						args << CallArg{ kind: .kwarg, name: expr.id, value: p.parse_expr()! }
					} else if has_kwargs {
						return p.syntax_error('non-keyword arg after keyword arg')
					} else {
						args << CallArg{ kind: .pos, value: expr }
					}
				}
				else {
					if has_kwargs { return p.syntax_error('non-keyword arg after keyword arg') }
					args << CallArg{ kind: .pos, value: expr }
				}
			}
		} else {
			args << CallArg{ kind: kind, value: expr }
			if kind == .kwarg_splat { has_kwargs = true }
		}
		if args.len > 2000 { return p.syntax_error('Too many arguments in function call') }
	}
	return args
}

fn (mut p Parser) parse_primary() !Expr {
	p.depth++
	if p.depth > parser_max_recursion {
		return p.syntax_error('template exceeds maximum recursion limits')
	}
	defer { p.depth-- }
	tok := p.advance() or { return p.syntax_error('unexpected end of input, expected expression') }
	match tok.typ {
		.ident {
			if tok.value == 'true' || tok.value == 'True' {
				return Const{ kind: .bool_, bool_value: true, span_: tok.span }
			}
			if tok.value == 'false' || tok.value == 'False' {
				return Const{ kind: .bool_, span_: tok.span }
			}
			if tok.value == 'none' || tok.value == 'None' {
				return Const{ kind: .none, span_: tok.span }
			}
			return Var{ id: tok.value, span_: tok.span }
		}
		.kw_true { return Const{ kind: .bool_, bool_value: true, span_: tok.span } }
		.kw_false { return Const{ kind: .bool_, span_: tok.span } }
		.kw_none { return Const{ kind: .none, span_: tok.span } }
		.string {
			mut value := tok.value
			for p.matches(.string) { value += p.advance() or { break }.value }
			return Const{ kind: .string, string_value: value, span_: p.expand_span(tok.span) }
		}
		.integer, .int128 { return constant_int(tok) }
		.float { return Const{ kind: .float_, float_value: tok.value.f64(), span_: tok.span } }
		.paren_open { return p.parse_tuple_or_expr(tok.span) }
		.bracket_open { return p.parse_list_expr(tok.span) }
		.brace_open { return p.parse_map_expr(tok.span) }
		else { return p.syntax_error('unexpected ${token_description(tok)}') }
	}
}

fn (mut p Parser) parse_tuple_or_expr(span Span) !Expr {
	if p.skip(.paren_close) { return Tuple{ span_: p.expand_span(span) } }
	expr := p.parse_expr()!
	if p.matches(.comma) {
		mut items := [expr]
		for {
			if p.skip(.paren_close) { break }
			p.expect(.comma, '`,`')!
			if p.skip(.paren_close) { break }
			items << p.parse_expr()!
		}
		return Tuple{ items: items, span_: p.expand_span(span) }
	}
	p.expect(.paren_close, '`)`')!
	return expr
}

fn (mut p Parser) parse_list_expr(span Span) !Expr {
	mut items := []Expr{}
	for {
		if p.skip(.bracket_close) { break }
		if items.len > 0 {
			p.expect(.comma, '`,`')!
			if p.skip(.bracket_close) { break }
		}
		items << p.parse_expr()!
	}
	return List{ items: items, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_map_expr(span Span) !Expr {
	mut keys := []Expr{}
	mut values := []Expr{}
	for {
		if p.skip(.brace_close) { break }
		if keys.len > 0 {
			p.expect(.comma, '`,`')!
			if p.skip(.brace_close) { break }
		}
		keys << p.parse_expr()!
		p.expect(.colon, '`:`')!
		values << p.parse_expr()!
	}
	return Map{ keys: keys, values: values, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_stmt() !Stmt {
	p.depth++
	if p.depth > parser_max_recursion {
		return p.syntax_error('template exceeds maximum recursion limits')
	}
	defer { p.depth-- }
	tok := p.advance() or { return p.syntax_error('unexpected end of input, expected block keyword') }
	if tok.typ != .ident {
		return p.unexpected(token_description(tok), 'statement')
	}
	span := tok.span
	return match tok.value {
		'for' { p.parse_for_stmt(span)! }
		'if' { p.parse_if_cond(span)! }
		'with' { p.parse_with_block(span)! }
		'set' { p.parse_set(span)! }
		'autoescape' { p.parse_autoescape(span)! }
		'filter' { p.parse_filter_block(span)! }
		'block' { p.parse_block(span)! }
		'extends' { p.parse_extends(span)! }
		'include' { p.parse_include(span)! }
		'import' { p.parse_import(span)! }
		'from' { p.parse_from_import(span)! }
		'macro' { p.parse_macro(span)! }
		'call' { p.parse_call_block(span)! }
		'continue' {
			if !p.in_loop { return p.syntax_error("'continue' must be placed inside a loop") }
			Continue{ span_: p.expand_span(span) }
		}
		'break' {
			if !p.in_loop { return p.syntax_error("'break' must be placed inside a loop") }
			Break{ span_: p.expand_span(span) }
		}
		'do' { p.parse_do(span)! }
		else { return p.syntax_error('unknown statement ${tok.value}') }
	}
}

fn reserved_name(name string) bool {
	return name in ['true', 'True', 'false', 'False', 'none', 'None', 'loop', 'self']
}

fn (mut p Parser) parse_assign_name(dotted bool) !Expr {
	ident := p.expect_ident('identifier')!
	name, span := ident.name, ident.span
	if reserved_name(name) {
		return p.syntax_error('cannot assign to reserved variable name ${name}')
	}
	mut result := Expr(Var{ id: name, span_: span })
	if dotted {
		for p.skip(.dot) {
			attr_ident := p.expect_ident('identifier')!
			attr, attr_span := attr_ident.name, attr_ident.span
			result = GetAttr{ expr: result, name: attr, span_: attr_span }
		}
	}
	return result
}

fn (mut p Parser) parse_assignment(dotted bool) !Expr {
	span := p.current_span()
	mut items := []Expr{}
	mut tuple := false
	for {
		if items.len > 0 { p.expect(.comma, '`,`')! }
		if p.matches_any([TokenType.paren_close, .variable_end, .block_end]) || p.matches_keyword('in') {
			break
		}
		item := if p.skip(.paren_open) {
			nested := p.parse_assignment(dotted)!
			p.expect(.paren_close, '`)`')!
			nested
		} else {
			p.parse_assign_name(dotted)!
		}
		items << item
		if p.matches(.comma) { tuple = true } else { break }
	}
	if !tuple && items.len == 1 { return items[0] }
	return List{ items: items, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_for_stmt(span Span) !Stmt {
	old := p.in_loop
	p.in_loop = true
	defer { p.in_loop = old }
	target := p.parse_assignment(false)!
	p.expect_keyword('in', 'in')!
	iter := p.parse_expr_no_if()!
	mut filter := ?Expr(none)
	if p.skip_keyword('if') { filter = ?Expr(p.parse_expr()!) }
	recursive := p.skip_keyword('recursive')
	p.expect(.block_end, 'end of block')!
	body := p.subparse('endfor|else')!
	mut else_body := []Stmt{}
	if p.skip_keyword('else') {
		p.expect(.block_end, 'end of block')!
		else_body = p.subparse('endfor')!
	}
	p.advance()
	return ForLoop{ target: target, iter: iter, filter_expr: filter, recursive: recursive, body: body, else_body: else_body, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_if_cond(span Span) !Stmt {
	expr := p.parse_expr_no_if()!
	p.expect(.block_end, 'end of block')!
	true_body := p.subparse('endif|else|elif')!
	mut false_body := []Stmt{}
	if tok := p.advance() {
		if is_keyword(tok, 'else') {
			p.expect(.block_end, 'end of block')!
			false_body = p.subparse('endif')!
			p.advance()
		} else if is_keyword(tok, 'elif') {
			false_body << p.parse_if_cond(tok.span)!
		}
	}
	return IfCond{ expr: expr, true_body: true_body, false_body: false_body, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_with_block(span Span) !Stmt {
	mut assignments := []Assignment{}
	for !p.matches(.block_end) {
		if assignments.len > 0 { p.expect(.comma, 'comma')! }
		target := if p.skip(.paren_open) {
			x := p.parse_assignment(false)!
			p.expect(.paren_close, '`)`')!
			x
		} else {
			p.parse_assign_name(false)!
		}
		p.expect(.assign, 'assignment operator')!
		assignments << Assignment{ target: target, value: p.parse_expr()! }
	}
	p.expect(.block_end, 'end of block')!
	body := p.subparse('endwith')!
	p.advance()
	return WithBlock{ assignments: assignments, body: body, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_set(span Span) !Stmt {
	target := p.parse_assignment(true)!
	if p.matches(.block_end) || p.matches(.pipe) {
		mut filter := ?Expr(none)
		if p.skip(.pipe) { filter = ?Expr(p.parse_filter_chain()!) }
		p.expect(.block_end, 'end of block')!
		body := p.subparse('endset')!
		p.advance()
		return SetBlock{ target: target, filter: filter, body: body, span_: p.expand_span(span) }
	}
	p.expect(.assign, 'assignment operator')!
	mut expr := p.parse_expr()!
	if p.skip(.comma) {
		mut items := [expr]
		tuple_span := p.current_span()
		for {
			if p.matches(.block_end) { break }
			items << p.parse_expr()!
			if !p.skip(.comma) { break }
		}
		expr = Tuple{ items: items, span_: p.expand_span(tuple_span) }
	}
	return Set{ target: target, expr: expr, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_filter_chain() !Expr {
	mut filter := ?Expr(none)
	for !p.matches(.block_end) {
		if filter != none { p.expect(.pipe, '`|`')! }
		ident := p.expect_ident('identifier')!
		name, span := ident.name, ident.span
		args := if p.matches(.paren_open) { p.parse_args()! } else { []CallArg{} }
		filter = Filter{ name: name, expr: filter, args: args, span_: p.expand_span(span) }
	}
	return filter or { return p.syntax_error('expected a filter') }
}

fn (mut p Parser) parse_autoescape(span Span) !Stmt {
	enabled := p.parse_expr()!
	p.expect(.block_end, 'end of block')!
	body := p.subparse('endautoescape')!
	p.advance()
	return AutoEscapeNode{ enabled: enabled, body: body, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_filter_block(span Span) !Stmt {
	filter := p.parse_filter_chain()!
	p.expect(.block_end, 'end of block')!
	body := p.subparse('endfilter')!
	p.advance()
	return FilterBlock{ filter: filter, body: body, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_block(span Span) !Stmt {
	if p.in_macro { return p.syntax_error('block tags in macros are not allowed') }
	old := p.in_loop
	p.in_loop = false
	defer { p.in_loop = old }
	name := p.expect_ident('identifier')!.name
	if p.matches_keyword('scoped') { p.advance() }
	required := p.skip_keyword('required')
	if p.blocks[name] { return p.syntax_error("block '${name}' defined twice") }
	p.blocks[name] = true
	p.expect(.block_end, 'end of block')!
	body := p.subparse('endblock')!
	p.advance()
	if required {
		for stmt in body {
			match stmt {
				EmitRaw {
					if stmt.raw.trim_space() != '' {
						return p.syntax_error('Required blocks can only contain comments or whitespace')
					}
				}
				else {
					return p.syntax_error('Required blocks can only contain comments or whitespace')
				}
			}
		}
	}
	if tok := p.current() {
		if tok.typ == .ident {
			if tok.value != name {
				return p.syntax_error('mismatching name on block. Got `${tok.value}`, expected `${name}`')
			}
			p.advance()
		}
	}
	return Block{ name: name, required: required, body: body, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_extends(span Span) !Stmt {
	return Extends{ name: p.parse_expr()!, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_include(span Span) !Stmt {
	name := p.parse_expr()!
	mut skipped := p.skip_context_marker()
	mut ignore := false
	if p.skip_keyword('ignore') {
		p.expect_keyword('missing', 'missing keyword')!
		if !skipped { skipped = p.skip_context_marker() }
		ignore = true
	}
	return Include{ name: name, ignore_missing: ignore, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_import(span Span) !Stmt {
	expr := p.parse_expr()!
	p.expect_keyword('as', 'as')!
	name := p.parse_expr()!
	p.skip_context_marker()
	return Import{ expr: expr, name: name, span_: p.expand_span(span) }
}

fn (mut p Parser) parse_from_import(span Span) !Stmt {
	expr := p.parse_expr()!
	p.expect_keyword('import', 'import')!
	mut names := []ImportName{}
	for {
		if p.skip_context_marker() || p.matches(.block_end) { break }
		if names.len > 0 { p.expect(.comma, '`,`')! }
		if p.skip_context_marker() || p.matches(.block_end) { break }
		name := p.parse_assign_name(false)!
		match name {
			Var {
				if name.id.starts_with('_') {
					return p.syntax_error('names starting with an underline can not be imported')
				}
			}
			else {}
		}
		mut alias := ?Expr(none)
		if p.skip_keyword('as') { alias = ?Expr(p.parse_assign_name(false)!) }
		names << ImportName{ name: name, alias: alias }
	}
	return FromImport{ expr: expr, names: names, span_: p.expand_span(span) }
}

fn (mut p Parser) skip_context_marker() bool {
	if p.skip_keyword('with') || p.skip_keyword('without') {
		p.expect_keyword('context', 'context') or {}
		return true
	}
	return false
}

fn (mut p Parser) parse_macro(span Span) !Stmt {
	name := p.expect_ident('identifier')!.name
	p.expect(.paren_open, '`(`')!
	mut args := []Expr{}
	mut defaults := []Expr{}
	p.parse_macro_args(mut args, mut defaults)!
	return p.parse_macro_body(args, defaults, name, span)
}

fn (mut p Parser) parse_macro_args(mut args []Expr, mut defaults []Expr) ! {
	for {
		if p.skip(.paren_close) { break }
		if args.len > 0 {
			p.expect(.comma, '`,`')!
			if p.skip(.paren_close) { break }
		}
		arg := p.parse_assign_name(false)!
		args << arg
		if p.skip(.assign) {
			defaults << p.parse_expr()!
		} else if defaults.len > 0 {
			p.expect(.assign, '`=`')!
		}
	}
}

fn (mut p Parser) parse_macro_body(args []Expr, defaults []Expr, name string, span Span) !Stmt {
	p.expect(.block_end, 'end of block')!
	old_loop := p.in_loop
	old_macro := p.in_macro
	p.in_loop = false
	p.in_macro = true
	defer {
		p.in_loop = old_loop
		p.in_macro = old_macro
	}
	end := if name == '' { 'endcall' } else { 'endmacro' }
	mut actual_name := name
	if actual_name == '' { actual_name = 'caller' }
	body := p.subparse(end)!
	p.advance()
	return Macro{ name: actual_name, args: args, defaults: defaults, body: body, span_: p.expand_span(span) }
}

fn expr_description(expr Expr) string {
	return match expr {
		Var { 'variable' }
		Const { 'constant' }
		Call { 'call' }
		List { 'list literal' }
		Tuple { 'tuple literal' }
		Map { 'map literal' }
		Test { 'test expression' }
		Filter { 'filter expression' }
		else { 'expression' }
	}
}

fn (mut p Parser) parse_call_block(span Span) !Stmt {
	mut args := []Expr{}
	mut defaults := []Expr{}
	if p.skip(.paren_open) { p.parse_macro_args(mut args, mut defaults)! }
	expr := p.parse_expr()!
	if expr !is Call {
		return p.syntax_error('expected call expression in call block, got ${expr_description(expr)}')
	}
	call := expr as Call
	call_span := call.span_
	macro_decl := p.parse_macro_body(args, defaults, '', span)! as Macro
	return CallBlock{ call: call, call_span: call_span, macro_decl: macro_decl, macro_span: p.expand_span(span), span_: p.expand_span(span) }
}

fn (mut p Parser) parse_do(span Span) !Stmt {
	expr := p.parse_expr()!
	if expr !is Call {
		return p.syntax_error('expected call expression in do block, got ${expr_description(expr)}')
	}
	call := expr as Call
	return Do{ call: call, call_span: call.span_, span_: p.expand_span(span) }
}

fn end_matches(tok Token, endings string) bool {
	if endings == '' { return false }
	return endings.split('|').any(is_keyword(tok, it))
}

fn (mut p Parser) subparse(endings string) ![]Stmt {
	mut stmts := []Stmt{}
	for {
		tok := p.advance() or { break }
		match tok.typ {
			.template_data { stmts << EmitRaw{ raw: tok.value, span_: tok.span } }
			.variable_start {
				expr := p.parse_expr()!
				stmts << EmitExpr{ expr: expr, span_: p.expand_span(tok.span) }
				p.expect(.variable_end, 'end of variable block')!
			}
			.block_start {
				if current := p.current() {
					if end_matches(current, endings) { return stmts }
				} else {
					return p.syntax_error('unexpected end of input, expected keyword')
				}
				stmt := p.parse_stmt()!
				stmts << stmt
				p.expect(.block_end, 'end of block')!
			}
			else { return p.syntax_error('unexpected token ${tok.typ}') }
		}
	}
	return stmts
}
