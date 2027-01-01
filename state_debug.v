module j2

// attach_error_info adds template name, source, span and referenced locals
// to engine errors when debug mode is enabled.
fn (s &State) attach_error_info(err IError, span ?Span, referenced map[string]bool) IError {
	if !s.env.debug {
		return err
	}
	mut e := as_error(err) or { return err }
	if e.name.len == 0 {
		e.name = s.name
	}
	if e.source.len == 0 {
		e.source = s.source
	}
	if e.span == none {
		if sp := span {
			e.span = sp
		}
	}
	if e.debug_info == none {
		e.debug_info = s.make_debug_info(referenced)
	}
	return err
}

fn (s &State) attach_stmt_error_info(err IError, stmt Stmt) IError {
	if !s.env.debug {
		return err
	}
	mut referenced := map[string]bool{}
	collect_referenced_names_stmt(stmt, mut referenced)
	return s.attach_error_info(err, stmt.span(), referenced)
}

fn (s &State) attach_expr_error_info(err IError, expr Expr) IError {
	if !s.env.debug {
		return err
	}
	mut referenced := map[string]bool{}
	collect_referenced_names_expr(expr, mut referenced)
	return s.attach_error_info(err, expr.span(), referenced)
}

fn (s &State) make_debug_info(referenced map[string]bool) DebugInfo {
	mut locals := map[string]string{}
	for name, _ in referenced {
		val := s.lookup(name)
		if !val.is_undefined() {
			locals[name] = val.repr()
		}
	}
	return DebugInfo{
		template_source:   s.source
		referenced_locals: locals
	}
}

fn collect_referenced_names_stmt(stmt Stmt, mut referenced map[string]bool) {
	match stmt {
		EmitExpr {
			collect_referenced_names_expr(stmt.expr, mut referenced)
		}
		ForLoop {
			collect_referenced_names_expr(stmt.iter, mut referenced)
			collect_referenced_names_opt(stmt.filter_expr, mut referenced)
		}
		IfCond {
			collect_referenced_names_expr(stmt.expr, mut referenced)
		}
		WithBlock {
			for a in stmt.assignments {
				collect_referenced_names_expr(a.value, mut referenced)
			}
		}
		Set {
			collect_referenced_names_expr(stmt.expr, mut referenced)
		}
		SetBlock {
			collect_referenced_names_opt(stmt.filter, mut referenced)
		}
		AutoEscapeNode {
			collect_referenced_names_expr(stmt.enabled, mut referenced)
		}
		FilterBlock {
			collect_referenced_names_expr(stmt.filter, mut referenced)
		}
		Extends {
			collect_referenced_names_expr(stmt.name, mut referenced)
		}
		Include {
			collect_referenced_names_expr(stmt.name, mut referenced)
		}
		Import {
			collect_referenced_names_expr(stmt.expr, mut referenced)
		}
		FromImport {
			collect_referenced_names_expr(stmt.expr, mut referenced)
		}
		CallBlock {
			collect_referenced_names_expr(stmt.call, mut referenced)
		}
		Do {
			collect_referenced_names_expr(stmt.call, mut referenced)
		}
		else {}
	}
}

fn collect_referenced_names_opt(expr ?Expr, mut referenced map[string]bool) {
	if e := expr {
		collect_referenced_names_expr(e, mut referenced)
	}
}

fn collect_referenced_names_args(args []CallArg, mut referenced map[string]bool) {
	for arg in args {
		collect_referenced_names_expr(arg.value, mut referenced)
	}
}

fn collect_referenced_names_expr(expr Expr, mut referenced map[string]bool) {
	match expr {
		Var {
			referenced[expr.id] = true
		}
		UnaryOp {
			collect_referenced_names_expr(expr.expr, mut referenced)
		}
		BinOp {
			collect_referenced_names_expr(expr.left, mut referenced)
			collect_referenced_names_expr(expr.right, mut referenced)
		}
		Compare {
			collect_referenced_names_expr(expr.expr, mut referenced)
			for op in expr.ops {
				collect_referenced_names_expr(op.expr, mut referenced)
			}
		}
		IfExpr {
			collect_referenced_names_expr(expr.test_expr, mut referenced)
			collect_referenced_names_expr(expr.true_expr, mut referenced)
			collect_referenced_names_opt(expr.false_expr, mut referenced)
		}
		Filter {
			collect_referenced_names_opt(expr.expr, mut referenced)
			collect_referenced_names_args(expr.args, mut referenced)
		}
		Test {
			collect_referenced_names_expr(expr.expr, mut referenced)
			collect_referenced_names_args(expr.args, mut referenced)
		}
		GetAttr {
			collect_referenced_names_expr(expr.expr, mut referenced)
		}
		GetItem {
			collect_referenced_names_expr(expr.expr, mut referenced)
			collect_referenced_names_expr(expr.subscript_expr, mut referenced)
		}
		Slice {
			collect_referenced_names_expr(expr.expr, mut referenced)
			collect_referenced_names_opt(expr.start, mut referenced)
			collect_referenced_names_opt(expr.stop, mut referenced)
			collect_referenced_names_opt(expr.step, mut referenced)
		}
		Call {
			collect_referenced_names_expr(expr.expr, mut referenced)
			collect_referenced_names_args(expr.args, mut referenced)
		}
		List {
			for item in expr.items {
				collect_referenced_names_expr(item, mut referenced)
			}
		}
		Tuple {
			for item in expr.items {
				collect_referenced_names_expr(item, mut referenced)
			}
		}
		Map {
			for k in expr.keys {
				collect_referenced_names_expr(k, mut referenced)
			}
			for v in expr.values {
				collect_referenced_names_expr(v, mut referenced)
			}
		}
		else {}
	}
}
