module j2

import strings

fn parser_quote(value string) string {
	mut out := '"'
	for ch in value.bytes() {
		out += match ch {
			`\\` { '\\\\' }
			`"` { '\\"' }
			`\n` { '\\n' }
			`\r` { '\\r' }
			`\t` { '\\t' }
			else { ch.ascii_str() }
		}
	}
	return out + '"'
}

fn debug_string(node Node, indent int) string {
	ind := '    '.repeat(indent)
	ind1 := '    '.repeat(indent + 1)
	return match node {
		TemplateNode {
			'Template {\n${ind1}children: ${debug_stmts(node.children, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		EmitRaw {
			'EmitRaw {\n${ind1}raw: ${parser_quote(node.raw)},\n${ind}}${format_span(node.span_)}'
		}
		EmitExpr {
			'EmitExpr {\n${ind1}expr: ${debug_string(node.expr, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		ForLoop {
			'ForLoop {\n${ind1}target: ${debug_string(node.target, indent + 1)},\n${ind1}iter: ${debug_string(node.iter, indent + 1)},\n${ind1}filter_expr: ${optional_expr(node.filter_expr, indent + 1)},\n${ind1}recursive: ${node.recursive},\n${ind1}body: ${debug_stmts(node.body, indent + 1)},\n${ind1}else_body: ${debug_stmts(node.else_body, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		IfCond {
			'IfCond {\n${ind1}expr: ${debug_string(node.expr, indent + 1)},\n${ind1}true_body: ${debug_stmts(node.true_body, indent + 1)},\n${ind1}false_body: ${debug_stmts(node.false_body, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		WithBlock { debug_with(node, indent) }
		Set {
			'Set {\n${ind1}target: ${debug_string(node.target, indent + 1)},\n${ind1}expr: ${debug_string(node.expr, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		SetBlock {
			'SetBlock {\n${ind1}target: ${debug_string(node.target, indent + 1)},\n${ind1}filter: ${optional_expr(node.filter, indent + 1)},\n${ind1}body: ${debug_stmts(node.body, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		AutoEscapeNode {
			'AutoEscape {\n${ind1}enabled: ${debug_string(node.enabled, indent + 1)},\n${ind1}body: ${debug_stmts(node.body, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		FilterBlock {
			'FilterBlock {\n${ind1}filter: ${debug_string(node.filter, indent + 1)},\n${ind1}body: ${debug_stmts(node.body, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		Block {
			'Block {\n${ind1}name: ${parser_quote(node.name)},\n${ind1}required: ${node.required},\n${ind1}body: ${debug_stmts(node.body, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		Extends {
			'Extends {\n${ind1}name: ${debug_string(node.name, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		Include {
			'Include {\n${ind1}name: ${debug_string(node.name, indent + 1)},\n${ind1}ignore_missing: ${node.ignore_missing},\n${ind}}${format_span(node.span_)}'
		}
		Import {
			'Import {\n${ind1}expr: ${debug_string(node.expr, indent + 1)},\n${ind1}name: ${debug_string(node.name, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		FromImport { debug_from_import(node, indent) }
		Macro {
			'Macro {\n${ind1}name: ${parser_quote(node.name)},\n${ind1}args: ${debug_exprs(node.args, indent + 1)},\n${ind1}defaults: ${debug_exprs(node.defaults, indent + 1)},\n${ind1}body: ${debug_stmts(node.body, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		CallBlock {
			'CallBlock {\n${ind1}call: ${debug_call_inner(node.call, indent + 1)}${format_span(node.call_span)},\n${ind1}macro_decl: ${debug_string(node.macro_decl, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		Do {
			'Do {\n${ind1}call: ${debug_call_inner(node.call, indent + 1)}${format_span(node.call_span)},\n${ind}}${format_span(node.span_)}'
		}
		Continue { 'Continue${format_span(node.span_)}' }
		Break { 'Break${format_span(node.span_)}' }
		Var { 'Var {\n${ind1}id: ${parser_quote(node.id)},\n${ind}}${format_span(node.span_)}' }
		Const { 'Const {\n${ind1}value: ${format_const(node)},\n${ind}}${format_span(node.span_)}' }
		UnaryOp {
			'UnaryOp {\n${ind1}op: ${node.op.str().capitalize()},\n${ind1}expr: ${debug_string(node.expr, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		BinOp {
			'BinOp {\n${ind1}op: ${binop_name(node.op)},\n${ind1}left: ${debug_string(node.left, indent + 1)},\n${ind1}right: ${debug_string(node.right, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		Compare { debug_compare(node, indent) }
		IfExpr {
			'IfExpr {\n${ind1}test_expr: ${debug_string(node.test_expr, indent + 1)},\n${ind1}true_expr: ${debug_string(node.true_expr, indent + 1)},\n${ind1}false_expr: ${optional_expr(node.false_expr, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		Filter {
			'Filter {\n${ind1}name: ${parser_quote(node.name)},\n${ind1}expr: ${optional_expr(node.expr, indent + 1)},\n${ind1}args: ${debug_args(node.args, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		Test {
			'Test {\n${ind1}name: ${parser_quote(node.name)},\n${ind1}expr: ${debug_string(node.expr, indent + 1)},\n${ind1}args: ${debug_args(node.args, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		GetAttr {
			'GetAttr {\n${ind1}expr: ${debug_string(node.expr, indent + 1)},\n${ind1}name: ${parser_quote(node.name)},\n${ind}}${format_span(node.span_)}'
		}
		GetItem {
			'GetItem {\n${ind1}expr: ${debug_string(node.expr, indent + 1)},\n${ind1}subscript_expr: ${debug_string(node.subscript_expr, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		Slice {
			'Slice {\n${ind1}expr: ${debug_string(node.expr, indent + 1)},\n${ind1}start: ${optional_expr(node.start, indent + 1)},\n${ind1}stop: ${optional_expr(node.stop, indent + 1)},\n${ind1}step: ${optional_expr(node.step, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		Call {
			'Call {\n${ind1}expr: ${debug_string(node.expr, indent + 1)},\n${ind1}args: ${debug_args(node.args, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		List {
			'List {\n${ind1}items: ${debug_exprs(node.items, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		Tuple {
			'Tuple {\n${ind1}items: ${debug_exprs(node.items, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
		Map {
			'Map {\n${ind1}keys: ${debug_exprs(node.keys, indent + 1)},\n${ind1}values: ${debug_exprs(node.values, indent + 1)},\n${ind}}${format_span(node.span_)}'
		}
	}
}

fn format_span(span Span) string {
	return ' @ ${span.start_line}:${span.start_col}-${span.end_line}:${span.end_col}'
}

fn optional_expr(expr ?Expr, indent int) string {
	return if e := expr {
		'Some(\n${'    '.repeat(indent + 1)}${debug_string(e, indent + 1)},\n${'    '.repeat(indent)})'
	} else {
		'None'
	}
}

fn debug_stmts(items []Stmt, indent int) string {
	if items.len == 0 { return '[]' }
	return '[\n' + items.map('${'    '.repeat(indent + 1)}${debug_string(it, indent + 1)},\n').join('') + '${'    '.repeat(indent)}]'
}

fn debug_exprs(items []Expr, indent int) string {
	if items.len == 0 { return '[]' }
	return '[\n' + items.map('${'    '.repeat(indent + 1)}${debug_string(it, indent + 1)},\n').join('') + '${'    '.repeat(indent)}]'
}

fn debug_call_inner(call Call, indent int) string {
	ind := '    '.repeat(indent)
	ind1 := '    '.repeat(indent + 1)
	return 'Call {\n${ind1}expr: ${debug_string(call.expr, indent + 1)},\n${ind1}args: ${debug_args(call.args, indent + 1)},\n${ind}}'
}

fn debug_args(args []CallArg, indent int) string {
	if args.len == 0 { return '[]' }
	mut out := strings.new_builder(32)
	ind := '    '.repeat(indent)
	ind1 := '    '.repeat(indent + 1)
	ind2 := '    '.repeat(indent + 2)
	out.write_string('[\n')
	for arg in args {
		match arg.kind {
			.pos {
				out.write_string('${ind1}Pos(\n${ind2}${debug_string(arg.value, indent + 2)},\n${ind1})')
			}
			.kwarg {
				out.write_string('${ind1}Kwarg(\n${ind2}${parser_quote(arg.name)},\n${ind2}${debug_string(arg.value, indent + 2)},\n${ind1})')
			}
			.pos_splat {
				out.write_string('${ind1}PosSplat(\n${ind2}${debug_string(arg.value, indent + 2)},\n${ind1})')
			}
			.kwarg_splat {
				out.write_string('${ind1}KwargSplat(\n${ind2}${debug_string(arg.value, indent + 2)},\n${ind1})')
			}
		}
		out.write_string(',\n')
	}
	out.write_string('${ind}]')
	return out.str()
}

fn format_const(value Const) string {
	return match value.kind {
		.none { 'None' }
		.bool_ {
			if value.bool_value { 'True' } else { 'False' }
		}
		.string { python_string(value.string_value) }
		.int_ { value.int_value.str() }
		.float_ {
			if value.float_value == i64(value.float_value) {
				'${value.float_value:.1f}'
			} else {
				value.float_value.str()
			}
		}
		.big { value.big_value }
	}
}

fn python_string(value string) string {
	if !value.contains("'") {
		return "'" + value.replace('\\', '\\\\').replace('\n', '\\n').replace('\r', '\\r').replace('\t', '\\t') + "'"
	}
	return parser_quote(value)
}

fn binop_name(op BinOpKind) string {
	return match op {
		.sc_and { 'ScAnd' }
		.sc_or { 'ScOr' }
		.floor_div { 'FloorDiv' }
		.concat { 'Concat' }
		.in_ { 'In' }
		else { op.str().capitalize() }
	}
}

fn debug_with(value WithBlock, indent int) string {
	mut out := 'WithBlock {\n${'    '.repeat(indent + 1)}assignments: [\n'
	for x in value.assignments {
		out += '${'    '.repeat(indent + 2)}(\n${'    '.repeat(indent + 3)}${debug_string(x.target, indent + 3)},\n${'    '.repeat(indent + 3)}${debug_string(x.value, indent + 3)},\n${'    '.repeat(indent + 2)}),\n'
	}
	return out + '${'    '.repeat(indent + 1)}],\n${'    '.repeat(indent + 1)}body: ${debug_stmts(value.body, indent + 1)},\n${'    '.repeat(indent)}}${format_span(value.span_)}'
}

fn debug_from_import(value FromImport, indent int) string {
	mut out := 'FromImport {\n${'    '.repeat(indent + 1)}expr: ${debug_string(value.expr, indent + 1)},\n${'    '.repeat(indent + 1)}names: [\n'
	for x in value.names {
		out += '${'    '.repeat(indent + 2)}(\n${'    '.repeat(indent + 3)}${debug_string(x.name, indent + 3)},\n${'    '.repeat(indent + 3)}${optional_expr(x.alias, indent + 3)},\n${'    '.repeat(indent + 2)}),\n'
	}
	return out + '${'    '.repeat(indent + 1)}],\n${'    '.repeat(indent)}}${format_span(value.span_)}'
}

fn debug_compare(value Compare, indent int) string {
	mut out := 'Compare {\n${'    '.repeat(indent + 1)}expr: ${debug_string(value.expr, indent + 1)},\n${'    '.repeat(indent + 1)}ops: ['
	if value.ops.len > 0 {
		out += '\n'
		for x in value.ops {
			out += '${'    '.repeat(indent + 2)}CompareOp {\n${'    '.repeat(indent + 3)}op: ${x.op.str().split('_').map(it.capitalize()).join('')},\n${'    '.repeat(indent + 3)}expr: ${debug_string(x.expr, indent + 3)},\n${'    '.repeat(indent + 2)}},\n'
		}
		out += '    '.repeat(indent + 1)
	}
	return out + '],\n${'    '.repeat(indent)}}${format_span(value.span_)}'
}
