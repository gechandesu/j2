module j2

import strings

const max_recursion = 500

// Scope is a shared variable frame; macros capture frames by reference.
@[heap]
struct Scope {
mut:
	vars map[string]Value
}

@[heap]
struct Output {
mut:
	buf strings.Builder
}

fn new_output() &Output {
	return &Output{
		buf: strings.new_builder(256)
	}
}

struct BlockLayer {
	body     []Stmt
	required bool
}

// BlockStack manages the inheritance chain of one block (child first).
@[heap]
struct BlockStack {
mut:
	layers []BlockLayer
	index  int
}

@[heap]
struct BlockMap {
mut:
	m map[string]&BlockStack
}

@[heap]
struct MacroDefinition {
	macro  Macro
	state  &State
	scopes []&Scope
}

@[heap]
struct MacroMap {
mut:
	m map[string]&MacroDefinition
}

@[heap]
struct TempStore {
mut:
	values map[string]Value
}

// LoopRecurse holds the loop that `loop(...)` recurses into.
@[heap]
struct LoopRecurse {
	loop ForLoop
}

// LoopControl signals `break` and `continue`.
struct LoopControl {
	is_break bool
}

fn (e LoopControl) code() int {
	return 0
}

fn (e LoopControl) msg() string {
	return if e.is_break { 'break' } else { 'continue' }
}

// ExtendsExecuted signals that a parent template was rendered.
struct ExtendsExecuted {
	dummy bool
}

fn (e ExtendsExecuted) code() int {
	return 0
}

fn (e ExtendsExecuted) msg() string {
	return 'extends executed'
}

// State holds the evaluation state during rendering. It is passed to
// filters, tests and functions and is returned by `eval_to_state`.
@[heap]
pub struct State {
mut:
	env                &Environment
	name               string
	source             string
	auto_escape        AutoEscape
	scopes             []&Scope
	blocks             &BlockMap
	macros             &MacroMap
	out                &Output
	depth              int
	current_block      string
	loop_recurse       ?&LoopRecurse
	undefined_behavior UndefinedBehavior
	temps              &TempStore
	fuel_tracker       ?&FuelTracker
	root_context       Value
	stack_low          u64
	stack_probed       bool
}

pub struct FuelLevels {
pub:
	consumed  u64
	remaining u64
}

fn new_state(env &Environment, name string, source string, ctx Value) &State {
	mut root := &Scope{}
	mut root_context := Value.undefined()
	if m := ctx.as_map() {
		for k, v in m {
			root.vars[k] = v
		}
	} else if o := ctx.obj {
		if _ := o.keys() {
			root_context = ctx
		} else if o.object_repr() == .map_ {
			root_context = ctx
		}
	}
	mut tracker := ?&FuelTracker(none)
	if fuel := env.fuel {
		tracker = new_fuel_tracker(fuel)
	}
	return &State{
		env:                env
		name:               name
		source:             source
		auto_escape:        env.auto_escape_fn(name)
		scopes:             [root]
		blocks:             &BlockMap{}
		macros:             &MacroMap{}
		out:                new_output()
		undefined_behavior: env.undefined_behavior
		temps:              &TempStore{}
		fuel_tracker:       tracker
		root_context:       root_context
	}
}

fn err_new(kind ErrorKind, msg string) &J2Error {
	return new_error(kind, msg)
}

fn err_at(kind ErrorKind, msg string, span Span) &J2Error {
	mut e := new_error(kind, msg)
	e.span = span
	return e
}

fn wrap_eval_error(err IError, span Span) IError {
	if mut e := as_error(err) {
		if e.span == none {
			e.span = span
		}
		return err
	}
	if err is LoopControl || err is ExtendsExecuted {
		return err
	}
	return err_at(.invalid_operation, err.msg(), span)
}

pub fn (s &State) env() &Environment {
	return s.env
}

pub fn (s &State) name() string {
	return s.name
}

pub fn (s &State) auto_escape() AutoEscape {
	return s.auto_escape
}

// auto_escape_enabled reports whether the current scope escapes output.
pub fn (s &State) auto_escape_enabled() bool {
	return !s.auto_escape.is_none()
}

pub fn (s &State) fuel_levels() ?FuelLevels {
	if ft := s.fuel_tracker {
		return FuelLevels{
			consumed:  ft.consumed_fuel()
			remaining: ft.remaining_fuel()
		}
	}
	return none
}

pub fn (s &State) undefined_behavior() UndefinedBehavior {
	return s.undefined_behavior
}

pub fn (s &State) get_filter(name string) ?FilterFn {
	return s.env.get_filter(name)
}

pub fn (s &State) get_test(name string) ?TestFn {
	return s.env.get_test(name)
}

fn (s &State) is_strict_undefined() bool {
	return s.undefined_behavior == .strict
}

fn (s &State) is_strict_or_semi_strict() bool {
	return s.undefined_behavior == .strict || s.undefined_behavior == .semi_strict
}

fn (s &State) handle_undefined(parent_was_undefined bool) !Value {
	if s.undefined_behavior == .chainable {
		return Value.undefined()
	}
	if parent_was_undefined {
		return err_new(.undefined_var, 'undefined value')
	}
	return Value.undefined()
}

fn (s &State) is_true(val Value) !bool {
	if val.is_undefined() && s.is_strict_undefined() && !val.is_silent_undefined() {
		return err_new(.undefined_var, 'undefined value')
	}
	return val.is_true()
}

fn (s &State) assert_iterable(val Value) ! {
	if val.is_undefined() && s.is_strict_or_semi_strict() && !val.is_silent_undefined() {
		return err_new(.undefined_var, 'undefined value')
	}
}

fn (mut s State) begin_capture() &Output {
	old := s.out
	s.out = new_output()
	return old
}

fn (mut s State) end_capture(old &Output) string {
	mut cur := s.out
	result := cur.buf.str()
	s.out = old
	return result
}

fn (mut s State) write_str(text string) {
	mut out := s.out
	out.buf.write_string(text)
}

fn (s &State) output_string() string {
	return s.out.buf.bytestr()
}

fn (mut s State) render_block_layer(name string, body []Stmt) !string {
	old := s.begin_capture()
	old_block := s.current_block
	s.current_block = name
	s.push_scope()
	for stmt in body {
		s.eval_stmt(stmt) or {
			s.pop_scope()
			s.current_block = old_block
			s.end_capture(old)
			return err
		}
	}
	s.pop_scope()
	s.current_block = old_block
	return s.end_capture(old)
}

// render_block renders a single block by name; useful after `eval_to_state`.
pub fn (mut s State) render_block(name string) !string {
	bs := s.blocks.m[name] or { return err_new(.invalid_operation, 'block not found: ${name}') }
	if bs.layers.len == 0 {
		return err_new(.invalid_operation, 'block not found: ${name}')
	}
	if bs.layers.len == 1 && bs.layers[0].required {
		return err_new(.invalid_operation, "Required block '${name}' not found")
	}
	return s.render_block_layer(name, bs.layers[0].body)
}

// call_macro calls a macro defined by the evaluated template.
pub fn (mut s State) call_macro(name string, args []Value) !Value {
	return s.call_macro_kw(name, args, map[string]Value{})
}

pub fn (mut s State) call_macro_kw(name string, args []Value, kwargs map[string]Value) !Value {
	def := s.macros.m[name] or { return err_new(.invalid_operation, 'macro not found: ${name}') }
	m := new_macro_callable_from_definition(def, Value.undefined())
	return m.call(args, kwargs)
}

// exports returns top-level variables and macros; names starting with `_` are private.
pub fn (s &State) exports() map[string]Value {
	mut exports := map[string]Value{}
	if s.scopes.len > 0 {
		for k, v in s.scopes[0].vars {
			exports[k] = v
		}
	}
	if o := s.root_context.obj {
		if keys := o.keys() {
			for key in keys {
				exports[key] = s.root_context.get_attr(key)
			}
		}
	}
	for name, def in s.macros.m {
		exports[name] = Value.from_object(new_macro_callable_from_definition(def, Value.undefined()))
	}
	mut result := map[string]Value{}
	for name, v in exports {
		if !name.starts_with('_') {
			result[name] = v
		}
	}
	return result
}

// known_variables lists all names visible from the current state.
pub fn (s &State) known_variables() []string {
	mut seen := map[string]bool{}
	for i := s.scopes.len - 1; i >= 0; i-- {
		for key, _ in s.scopes[i].vars {
			seen[key] = true
		}
	}
	if o := s.root_context.obj {
		if keys := o.keys() {
			for key in keys {
				seen[key] = true
			}
		}
	}
	for name, _ in s.macros.m {
		seen[name] = true
	}
	for name, _ in s.env.globals {
		seen[name] = true
	}
	for name, _ in s.env.functions {
		seen[name] = true
	}
	mut vars := seen.keys()
	vars.sort()
	return vars
}

pub fn (s &State) block_names() []string {
	return s.blocks.m.keys()
}

pub fn (s &State) macro_names() []string {
	return s.macros.m.keys()
}

// current_block returns the block being rendered or an empty string.
pub fn (s &State) current_block() string {
	return s.current_block
}

// apply_filter invokes a registered filter.
pub fn (mut s State) apply_filter(name string, val Value, args []Value, kwargs map[string]Value) !Value {
	f := s.env.get_filter(name) or { return err_new(.unknown_filter, name) }
	return f(mut s, val, args, kwargs)
}

// perform_test invokes a registered test.
pub fn (mut s State) perform_test(name string, val Value, args []Value) !bool {
	t := s.env.get_test(name) or { return err_new(.unknown_test, name) }
	return t(mut s, val, args)
}

// format renders a value like `{{ value }}` would, honoring auto-escaping.
pub fn (mut s State) format(val Value) !string {
	return s.format_value(val, true)
}

// format_escaped formats a value for insertion into a safe string; when
// escaping is disabled the template's initial mode is used, falling back to HTML.
pub fn (mut s State) format_escaped(val Value) !string {
	if val.is_safe() {
		return val.str()
	}
	mut ae := s.auto_escape
	if ae.is_none() {
		ae = s.env.auto_escape_fn(s.name)
		if ae.is_none() {
			ae = auto_escape_html
		}
	}
	old := s.auto_escape
	s.auto_escape = ae
	result := s.format_value(val, false) or {
		s.auto_escape = old
		return err
	}
	s.auto_escape = old
	return result
}

// get_temp retrieves a render-global temporary value.
pub fn (s &State) get_temp(name string) ?Value {
	return s.temps.values[name] or { return none }
}

// set_temp stores a temporary value and returns the previous one.
pub fn (mut s State) set_temp(name string, val Value) ?Value {
	mut temps := s.temps
	old := temps.values[name] or {
		temps.values[name] = val
		return none
	}
	temps.values[name] = val
	return old
}

pub fn (mut s State) get_template(name string) !&Template {
	mut env := unsafe { s.env }
	return env.get_template(name)
}

// MacroCallable wraps a macro for invocation from templates and the host.
struct MacroCallable {
	ObjectBase
	macro      Macro
	state      &State
	caller     Value
	has_caller bool
	scopes     []&Scope
}

fn new_macro_definition(s &State, m Macro) &MacroDefinition {
	return &MacroDefinition{
		macro:  m
		state:  s
		scopes: s.scopes.clone()
	}
}

fn new_macro_callable_from_definition(def &MacroDefinition, caller Value) &MacroCallable {
	return &MacroCallable{
		macro:      def.macro
		state:      def.state
		caller:     caller
		has_caller: macro_uses_caller(def.macro)
		scopes:     def.scopes.clone()
	}
}

fn (m &MacroCallable) is_callable() bool {
	return true
}

fn (m &MacroCallable) call(args []Value, kwargs map[string]Value) !Value {
	mut st := unsafe { m.state }
	old_scopes := st.scopes
	st.scopes = m.scopes.clone()
	result := st.call_macro_with_values(m.macro, args, kwargs, m.caller) or {
		st.scopes = old_scopes
		return err
	}
	st.scopes = old_scopes
	return result
}

fn (m &MacroCallable) get_attr(name string) Value {
	match name {
		'name' {
			return Value.from_string(m.macro.name)
		}
		'arguments' {
			mut names := []Value{}
			for arg in m.macro.args {
				if arg is Var {
					names << Value.from_string(arg.id)
				} else {
					names << Value.undefined()
				}
			}
			return Value.from_seq(names)
		}
		'caller' {
			return Value.from_bool(m.has_caller)
		}
		else {
			return Value.undefined()
		}
	}
}

fn (m &MacroCallable) to_str() string {
	return '<macro ${m.macro.name}>'
}

// FunctionCallable wraps a global function as a callable value.
struct FunctionCallable {
	ObjectBase
	state &State
	f     FunctionFn = unsafe { nil }
	name  string
}

fn (f &FunctionCallable) is_callable() bool {
	return true
}

fn (f &FunctionCallable) call(args []Value, kwargs map[string]Value) !Value {
	mut st := unsafe { f.state }
	return f.f(mut st, args, kwargs)
}

fn (f &FunctionCallable) to_str() string {
	if f.name.len == 0 {
		return '<function>'
	}
	return '<function ${f.name}>'
}

fn macro_uses_caller(m Macro) bool {
	return stmts_use_caller(m.body)
}

fn stmts_use_caller(stmts []Stmt) bool {
	for stmt in stmts {
		if stmt_uses_caller(stmt) {
			return true
		}
	}
	return false
}

fn opt_expr_uses_caller(expr ?Expr) bool {
	if e := expr {
		return expr_uses_caller(e)
	}
	return false
}

fn stmt_uses_caller(stmt Stmt) bool {
	match stmt {
		EmitExpr {
			return expr_uses_caller(stmt.expr)
		}
		ForLoop {
			return expr_uses_caller(stmt.target) || expr_uses_caller(stmt.iter)
				|| opt_expr_uses_caller(stmt.filter_expr) || stmts_use_caller(stmt.body)
				|| stmts_use_caller(stmt.else_body)
		}
		IfCond {
			return expr_uses_caller(stmt.expr) || stmts_use_caller(stmt.true_body)
				|| stmts_use_caller(stmt.false_body)
		}
		WithBlock {
			for a in stmt.assignments {
				if expr_uses_caller(a.target) || expr_uses_caller(a.value) {
					return true
				}
			}
			return stmts_use_caller(stmt.body)
		}
		Set {
			return expr_uses_caller(stmt.target) || expr_uses_caller(stmt.expr)
		}
		SetBlock {
			return expr_uses_caller(stmt.target) || opt_expr_uses_caller(stmt.filter)
				|| stmts_use_caller(stmt.body)
		}
		Block {
			return stmts_use_caller(stmt.body)
		}
		Extends {
			return expr_uses_caller(stmt.name)
		}
		Import {
			return expr_uses_caller(stmt.expr) || expr_uses_caller(stmt.name)
		}
		FromImport {
			if expr_uses_caller(stmt.expr) {
				return true
			}
			for n in stmt.names {
				if expr_uses_caller(n.name) || opt_expr_uses_caller(n.alias) {
					return true
				}
			}
			return false
		}
		Include {
			return expr_uses_caller(stmt.name)
		}
		Macro {
			return stmts_use_caller(stmt.body)
		}
		FilterBlock {
			return expr_uses_caller(stmt.filter) || stmts_use_caller(stmt.body)
		}
		AutoEscapeNode {
			return expr_uses_caller(stmt.enabled) || stmts_use_caller(stmt.body)
		}
		Do {
			return expr_uses_caller(stmt.call)
		}
		CallBlock {
			return expr_uses_caller(stmt.call) || stmts_use_caller(stmt.macro_decl.body)
		}
		else {
			return false
		}
	}
}

fn call_args_use_caller(args []CallArg) bool {
	for arg in args {
		if expr_uses_caller(arg.value) {
			return true
		}
	}
	return false
}

fn exprs_use_caller(exprs []Expr) bool {
	for e in exprs {
		if expr_uses_caller(e) {
			return true
		}
	}
	return false
}

fn expr_uses_caller(expr Expr) bool {
	match expr {
		Var {
			return expr.id == 'caller'
		}
		UnaryOp {
			return expr_uses_caller(expr.expr)
		}
		BinOp {
			return expr_uses_caller(expr.left) || expr_uses_caller(expr.right)
		}
		Compare {
			if expr_uses_caller(expr.expr) {
				return true
			}
			for op in expr.ops {
				if expr_uses_caller(op.expr) {
					return true
				}
			}
			return false
		}
		IfExpr {
			return expr_uses_caller(expr.test_expr) || expr_uses_caller(expr.true_expr)
				|| opt_expr_uses_caller(expr.false_expr)
		}
		Filter {
			return opt_expr_uses_caller(expr.expr) || call_args_use_caller(expr.args)
		}
		Test {
			return expr_uses_caller(expr.expr) || call_args_use_caller(expr.args)
		}
		GetAttr {
			return expr_uses_caller(expr.expr)
		}
		GetItem {
			return expr_uses_caller(expr.expr) || expr_uses_caller(expr.subscript_expr)
		}
		Call {
			return expr_uses_caller(expr.expr) || call_args_use_caller(expr.args)
		}
		List {
			return exprs_use_caller(expr.items)
		}
		Tuple {
			return exprs_use_caller(expr.items)
		}
		Map {
			return exprs_use_caller(expr.keys) || exprs_use_caller(expr.values)
		}
		Slice {
			return expr_uses_caller(expr.expr) || opt_expr_uses_caller(expr.start)
				|| opt_expr_uses_caller(expr.stop) || opt_expr_uses_caller(expr.step)
		}
		else {
			return false
		}
	}
}

fn (mut s State) call_macro_with_values(m Macro, args []Value, kwargs map[string]Value, caller Value) !Value {
	s.depth++
	if s.depth > s.recursion_limit() || s.stack_exhausted() {
		return err_new(.invalid_operation, 'recursion limit exceeded')
	}
	defer {
		s.depth--
	}
	s.push_scope()
	defer {
		s.pop_scope()
	}
	if args.len > m.args.len {
		return err_new(.too_many_arguments, 'too many arguments')
	}
	mut remaining := kwargs.clone()
	for i, arg in m.args {
		if arg is Var {
			if val := remaining[arg.id] {
				if i < args.len {
					return err_new(.too_many_arguments, 'multiple values for argument')
				}
				s.set(arg.id, val)
				remaining.delete(arg.id)
				continue
			}
			if i < args.len {
				s.set(arg.id, args[i])
			} else {
				default_idx := i - m.args.len + m.defaults.len
				if default_idx >= 0 && default_idx < m.defaults.len {
					val := s.eval_expr(m.defaults[default_idx])!
					s.set(arg.id, val)
				} else {
					s.set(arg.id, Value.undefined())
				}
			}
		}
	}
	if remaining.len > 0 {
		return err_new(.too_many_arguments, 'too many keyword arguments')
	}
	if !caller.is_undefined() {
		s.set('caller', caller)
	}
	old := s.begin_capture()
	for stmt in m.body {
		s.eval_stmt(stmt) or {
			s.end_capture(old)
			return err
		}
	}
	return Value.from_safe_string(s.end_capture(old))
}

@[heap]
struct LoopChangedState {
mut:
	last_value  Value
	initialized bool
}

@[heap]
struct LoopPeek {
mut:
	peeked ?Value
}

// LoopObject is the `loop` variable.
struct LoopObject {
	ObjectBase
	index     int
	length    int
	depth     int
	items     []Value
	changed   &LoopChangedState
	prev_item Value
	pull      ?Object
	peek      &LoopPeek
	recurse   ?&LoopRecurse
	state     &State
}

fn (l &LoopObject) is_callable() bool {
	return true
}

fn (l &LoopObject) get_attr(name string) Value {
	match name {
		'index' {
			return Value.from_int(l.index + 1)
		}
		'index0' {
			return Value.from_int(l.index)
		}
		'revindex' {
			if l.length < 0 {
				return Value.undefined()
			}
			return Value.from_int(l.length - l.index)
		}
		'revindex0' {
			if l.length < 0 {
				return Value.undefined()
			}
			return Value.from_int(l.length - l.index - 1)
		}
		'first' {
			return Value.from_bool(l.index == 0)
		}
		'last' {
			if l.length < 0 {
				return Value.undefined()
			}
			return Value.from_bool(l.index == l.length - 1)
		}
		'length' {
			if l.length < 0 {
				return Value.undefined()
			}
			return Value.from_int(l.length)
		}
		'depth' {
			return Value.from_int(l.depth + 1)
		}
		'depth0' {
			return Value.from_int(l.depth)
		}
		'previtem' {
			if l.pull != none {
				return l.prev_item
			}
			if l.index > 0 {
				return l.items[l.index - 1]
			}
			return Value.undefined()
		}
		'nextitem' {
			if pull := l.pull {
				mut peek := unsafe { l.peek }
				if peek.peeked == none {
					if next := pull.pull_next() {
						peek.peeked = next
					}
				}
				if next := peek.peeked {
					return next
				}
				return Value.undefined()
			}
			if l.index < l.length - 1 {
				return l.items[l.index + 1]
			}
			return Value.undefined()
		}
		'cycle' {
			return Value.from_object(&LoopCycleCallable{
				index: l.index
			})
		}
		'changed' {
			return Value.from_object(&LoopChangedCallable{
				changed: l.changed
			})
		}
		else {
			return Value.undefined()
		}
	}
}

fn (l &LoopObject) to_str() string {
	return '<loop ${l.index}/${l.length}>'
}

fn (l &LoopObject) call(args []Value, _ map[string]Value) !Value {
	recurse := l.recurse or {
		return err_new(.invalid_operation, 'loop recursion cannot be called this way')
	}
	if args.len != 1 {
		return err_new(.invalid_operation, 'loop() takes exactly 1 argument')
	}
	mut st := unsafe { l.state }
	result := st.run_loop_recurse(recurse, args[0])!
	return Value.from_safe_string(result)
}

fn (l &LoopObject) to_map() ?map[string]Value {
	return {
		'index':     Value.from_int(l.index + 1)
		'index0':    Value.from_int(l.index)
		'revindex':  Value.from_int(l.length - l.index)
		'revindex0': Value.from_int(l.length - l.index - 1)
		'first':     Value.from_bool(l.index == 0)
		'last':      Value.from_bool(l.index == l.length - 1)
		'length':    Value.from_int(l.length)
		'depth':     Value.from_int(l.depth + 1)
		'depth0':    Value.from_int(l.depth)
		'previtem':  l.get_attr('previtem')
		'nextitem':  l.get_attr('nextitem')
	}
}

struct LoopCycleCallable {
	ObjectBase
	index int
}

fn (c &LoopCycleCallable) is_callable() bool {
	return true
}

fn (c &LoopCycleCallable) call(args []Value, _ map[string]Value) !Value {
	if args.len == 0 {
		return Value.undefined()
	}
	return args[c.index % args.len]
}

struct LoopChangedCallable {
	ObjectBase
	changed &LoopChangedState
}

fn (c &LoopChangedCallable) is_callable() bool {
	return true
}

fn (c &LoopChangedCallable) call(args []Value, _ map[string]Value) !Value {
	new_val := Value.from_seq(args)
	mut memo := unsafe { c.changed }
	changed := !memo.initialized || !new_val.equal(memo.last_value)
	if changed {
		memo.last_value = new_val
		memo.initialized = true
	}
	return Value.from_bool(changed)
}

// SelfObject exposes blocks as `self.blockname()`.
struct SelfObject {
	ObjectBase
	state &State
}

fn (so &SelfObject) get_attr(name string) Value {
	return Value.from_object(&BlockCallable{
		state:      so.state
		block_name: name
	})
}

struct BlockCallable {
	ObjectBase
	state      &State
	block_name string
}

fn (bc &BlockCallable) is_callable() bool {
	return true
}

fn (bc &BlockCallable) call(_ []Value, _ map[string]Value) !Value {
	mut st := unsafe { bc.state }
	bs := st.blocks.m[bc.block_name] or {
		return err_new(.invalid_operation, "block '${bc.block_name}' not found")
	}
	if bs.layers.len == 0 {
		return err_new(.invalid_operation, "block '${bc.block_name}' not found")
	}
	if bs.layers.len == 1 && bs.layers[0].required {
		return err_new(.invalid_operation, "Required block '${bc.block_name}' not found")
	}
	return Value.from_safe_string(st.render_block_layer(bc.block_name, bs.layers[0].body)!)
}

fn (mut s State) consume_fuel() ! {
	if mut ft := s.fuel_tracker {
		ft.consume(1)!
	}
}

fn (s &State) recursion_limit() int {
	return s.env.recursion_limit
}

fn (s &State) decorate_error(err IError) IError {
	return s.attach_error_info(err, none, map[string]bool{})
}

// lookup resolves a variable through scopes, context, macros, globals and functions.
pub fn (s &State) lookup(name string) Value {
	if name == 'self' {
		return Value.from_object(&SelfObject{
			state: s
		})
	}
	for i := s.scopes.len - 1; i >= 0; i-- {
		if v := s.scopes[i].vars[name] {
			return v
		}
	}
	if !s.root_context.is_undefined() {
		v := s.root_context.get_attr(name)
		if !v.is_undefined() {
			return v
		}
	}
	if def := s.macros.m[name] {
		return Value.from_object(new_macro_callable_from_definition(def, Value.undefined()))
	}
	if v := s.env.get_global(name) {
		return v
	}
	if f := s.env.get_function(name) {
		return Value.from_object(&FunctionCallable{
			state: s
			f:     f
			name:  name
		})
	}
	return Value.undefined()
}

// set assigns a variable in the innermost scope.
pub fn (mut s State) set(name string, val Value) {
	mut scope := s.scopes[s.scopes.len - 1]
	scope.vars[name] = val
}

fn (mut s State) push_scope() {
	s.scopes << &Scope{}
}

fn (mut s State) reset_scope() {
	mut scope := s.scopes[s.scopes.len - 1]
	scope.vars.clear()
}

fn (mut s State) pop_scope() {
	if s.scopes.len > 1 {
		s.scopes.delete_last()
	}
}

fn (mut s State) eval(tmpl TemplateNode) !string {
	mut extends_stmt := ?Extends(none)
	for stmt in tmpl.children {
		if stmt is Extends {
			if extends_stmt != none {
				return s.decorate_error(err_new(.invalid_operation, 'tried to extend a second time in a template'))
			}
			extends_stmt = stmt
		}
	}
	if ext := extends_stmt {
		mut blocks := s.blocks
		mut macros := s.macros
		for stmt in tmpl.children {
			if stmt is Block {
				blocks.m[stmt.name] = &BlockStack{
					layers: [BlockLayer{
						body:     stmt.body
						required: stmt.required
					}]
				}
			}
			if stmt is Macro {
				macros.m[stmt.name] = new_macro_definition(s, stmt)
			}
		}
		for stmt in tmpl.children {
			match stmt {
				Set {
					s.eval_set(stmt) or { return s.decorate_error(err) }
				}
				SetBlock {
					s.eval_set_block(stmt) or { return s.decorate_error(err) }
				}
				Import {
					s.eval_import(stmt) or { return s.decorate_error(err) }
				}
				FromImport {
					s.eval_from_import(stmt) or { return s.decorate_error(err) }
				}
				else {}
			}
		}
		s.eval_extends(ext) or {
			if err !is ExtendsExecuted {
				return s.decorate_error(err)
			}
		}
		return s.output_string()
	}
	for stmt in tmpl.children {
		s.eval_stmt(stmt) or { return s.decorate_error(err) }
	}
	return s.output_string()
}

fn (mut s State) eval_body(body []Stmt) ! {
	for stmt in body {
		s.eval_stmt(stmt)!
	}
}

fn (mut s State) eval_stmt(stmt Stmt) ! {
	s.eval_stmt_inner(stmt) or {
		if s.env.debug {
			return s.attach_stmt_error_info(err, stmt)
		}
		return err
	}
}

fn (mut s State) eval_stmt_inner(stmt Stmt) ! {
	s.consume_fuel()!
	match stmt {
		EmitRaw {
			s.write_str(stmt.raw)
		}
		EmitExpr {
			val := s.eval_expr(stmt.expr)!
			s.write_value(val)!
		}
		ForLoop {
			s.eval_for_loop(stmt)!
		}
		IfCond {
			s.eval_if_cond(stmt)!
		}
		WithBlock {
			s.eval_with_block(stmt)!
		}
		Set {
			s.eval_set(stmt)!
		}
		SetBlock {
			s.eval_set_block(stmt)!
		}
		Block {
			s.eval_block(stmt)!
		}
		Extends {
			s.eval_extends(stmt)!
		}
		Import {
			s.eval_import(stmt)!
		}
		FromImport {
			s.eval_from_import(stmt)!
		}
		Include {
			s.eval_include(stmt)!
		}
		Macro {
			mut macros := s.macros
			macros.m[stmt.name] = new_macro_definition(s, stmt)
		}
		FilterBlock {
			s.eval_filter_block(stmt)!
		}
		AutoEscapeNode {
			s.eval_auto_escape(stmt)!
		}
		Do {
			s.eval_call(stmt.call)!
		}
		Continue {
			return LoopControl{
				is_break: false
			}
		}
		Break {
			return LoopControl{
				is_break: true
			}
		}
		CallBlock {
			s.eval_call_block(stmt)!
		}
		else {
			return error('unsupported statement type')
		}
	}
}

// run_loop_body runs one iteration; it returns true when the loop should stop.
fn (mut s State) run_loop_body(body []Stmt) !bool {
	for stmt in body {
		s.eval_stmt(stmt) or {
			if err is LoopControl {
				return err.is_break
			}
			return err
		}
	}
	return false
}

fn (mut s State) eval_for_loop(loop ForLoop) ! {
	iter := s.eval_expr(loop.iter)!
	if o := iter.obj {
		if o.is_pull() {
			if loop.recursive || loop.filter_expr != none {
				mut items := []Value{}
				for {
					v := o.pull_next() or { break }
					items << v
				}
				return s.eval_for_loop_items(loop, items)
			}
			return s.eval_for_loop_pull(loop, o)
		}
	}
	mut items := iter.iter() or {
		if iter.is_undefined() || iter.is_none() {
			s.assert_iterable(iter)!
			[]Value{}
		} else {
			return err_new(.invalid_operation, '${iter.kind} is not iterable')
		}
	}
	return s.eval_for_loop_items(loop, items)
}

fn (mut s State) eval_for_loop_pull(loop ForLoop, pull Object) ! {
	if pull.pull_done() {
		s.eval_body(loop.else_body)!
		return
	}
	s.depth++
	if s.depth > s.recursion_limit() || s.stack_exhausted() {
		return err_new(.invalid_operation, 'recursion limit exceeded')
	}
	s.push_scope()
	defer {
		s.pop_scope()
		s.depth--
	}
	mut index := 0
	mut prev_item := Value.undefined()
	changed := &LoopChangedState{}
	mut peeked_item := ?Value(none)
	for {
		mut item := Value.undefined()
		if p := peeked_item {
			item = p
			peeked_item = none
		} else {
			item = pull.pull_next() or { break }
		}
		s.reset_scope()
		s.unpack_loop_target(loop.target, item)!
		peek := &LoopPeek{}
		s.set('loop', Value.from_object(&LoopObject{
			index:     index
			length:    -1
			depth:     s.depth - 1
			changed:   changed
			prev_item: prev_item
			pull:      pull
			peek:      peek
			recurse:   s.loop_recurse
			state:     s
		}))
		stop := s.run_loop_body(loop.body)!
		if stop {
			return
		}
		if p := peek.peeked {
			peeked_item = p
		}
		prev_item = item
		index++
	}
}

fn (mut s State) eval_for_loop_items(loop ForLoop, all_items []Value) ! {
	mut items := all_items.clone()
	if filter_expr := loop.filter_expr {
		mut filtered := []Value{cap: items.len}
		s.push_scope()
		for item in items {
			s.unpack_loop_target(loop.target, item) or {
				s.pop_scope()
				return err
			}
			cond := s.eval_expr(filter_expr) or {
				s.pop_scope()
				return err
			}
			truthy := s.is_true(cond) or {
				s.pop_scope()
				return wrap_eval_error(err, filter_expr.span())
			}
			if truthy {
				filtered << item
			}
		}
		s.pop_scope()
		items = filtered.clone()
	}
	if items.len == 0 {
		s.eval_body(loop.else_body)!
		return
	}
	s.depth++
	if s.depth > s.recursion_limit() || s.stack_exhausted() {
		return err_new(.invalid_operation, 'recursion limit exceeded')
	}
	s.push_scope()
	old_recurse := s.loop_recurse
	if loop.recursive {
		s.loop_recurse = &LoopRecurse{
			loop: loop
		}
	}
	defer {
		s.loop_recurse = old_recurse
		s.pop_scope()
		s.depth--
	}
	changed := &LoopChangedState{}
	for i, item in items {
		s.reset_scope()
		s.unpack_loop_target(loop.target, item)!
		s.set('loop', Value.from_object(&LoopObject{
			index:   i
			length:  items.len
			depth:   s.depth - 1
			items:   items
			changed: changed
			peek:    &LoopPeek{}
			recurse: s.loop_recurse
			state:   s
		}))
		if s.run_loop_body(loop.body)! {
			return
		}
	}
}

fn (mut s State) run_loop_recurse(recurse &LoopRecurse, iter_value Value) !string {
	s.depth++
	if s.depth > s.recursion_limit() || s.stack_exhausted() {
		return err_new(.invalid_operation, 'recursion limit exceeded')
	}
	s.push_scope()
	old_recurse := s.loop_recurse
	s.loop_recurse = recurse
	defer {
		s.loop_recurse = old_recurse
		s.pop_scope()
		s.depth--
	}
	nested_items := iter_value.iter() or {
		if iter_value.is_undefined() || iter_value.is_none() {
			s.assert_iterable(iter_value)!
			return ''
		}
		return err_new(.invalid_operation, 'cannot recurse because of non-iterable value')
	}
	loop := recurse.loop
	old := s.begin_capture()
	changed := &LoopChangedState{}
	for i, item in nested_items {
		s.reset_scope()
		s.unpack_loop_target(loop.target, item) or {
			s.end_capture(old)
			return err
		}
		s.set('loop', Value.from_object(&LoopObject{
			index:   i
			length:  nested_items.len
			depth:   s.depth - 1
			items:   nested_items
			changed: changed
			peek:    &LoopPeek{}
			recurse: recurse
			state:   s
		}))
		stop := s.run_loop_body(loop.body) or {
			s.end_capture(old)
			return err
		}
		if stop {
			break
		}
	}
	return s.end_capture(old)
}

fn (mut s State) unpack_target(target Expr, val Value) {
	match target {
		Var {
			s.set(target.id, val)
		}
		List {
			items := val.as_slice() or { val.iter() or { []Value{} } }
			for i, item in target.items {
				if i < items.len {
					s.unpack_target(item, items[i])
				} else {
					s.unpack_target(item, Value.undefined())
				}
			}
		}
		GetAttr {
			obj := s.eval_expr(target.expr) or { return }
			if o := obj.obj {
				o.set_attr(target.name, val)
			}
		}
		else {}
	}
}

fn (mut s State) unpack_loop_target(target Expr, val Value) ! {
	if target is List {
		items := val.as_slice() or {
			val.iter() or { return err_new(.invalid_operation, 'cannot unpack non-iterable') }
		}
		if items.len != target.items.len {
			return err_new(.invalid_operation, 'wrong number of values to unpack')
		}
	}
	s.unpack_target(target, val)
}

fn (mut s State) eval_if_cond(cond IfCond) ! {
	val := s.eval_expr(cond.expr)!
	truthy := s.is_true(val) or { return wrap_eval_error(err, cond.span_) }
	if truthy {
		s.eval_body(cond.true_body)!
	} else {
		s.eval_body(cond.false_body)!
	}
}

fn (mut s State) eval_with_block(block WithBlock) ! {
	s.push_scope()
	defer {
		s.pop_scope()
	}
	for assign in block.assignments {
		val := s.eval_expr(assign.value)!
		s.unpack_target(assign.target, val)
	}
	s.eval_body(block.body)!
}

fn (mut s State) eval_set(set Set) ! {
	val := s.eval_expr(set.expr)!
	s.unpack_target(set.target, val)
}

fn (mut s State) eval_set_block(block SetBlock) ! {
	old := s.begin_capture()
	for stmt in block.body {
		s.eval_stmt(stmt) or {
			s.end_capture(old)
			return err
		}
	}
	mut result := Value.from_string(s.end_capture(old))
	if f := block.filter {
		result = s.apply_filter_expr(f, result)!
	}
	s.unpack_target(block.target, result)
}

fn (mut s State) eval_extends(ext Extends) ! {
	name_val := s.eval_expr(ext.name)!
	name := name_val.as_string() or {
		return err_new(.invalid_operation, 'extends name must be a string')
	}
	resolved := s.env.join_template_path(name, s.name)
	parent := s.get_template(resolved)!
	s.depth++
	if s.depth > s.recursion_limit() || s.stack_exhausted() {
		return err_new(.invalid_operation, 'recursion limit exceeded')
	}
	defer {
		s.depth--
	}
	mut parent_extends := ?Extends(none)
	for stmt in parent.compiled.ast.children {
		if stmt is Extends {
			parent_extends = stmt
			break
		}
	}
	mut blocks := s.blocks
	mut macros := s.macros
	for stmt in parent.compiled.ast.children {
		if stmt is Block {
			if mut bs := blocks.m[stmt.name] {
				bs.layers << BlockLayer{
					body:     stmt.body
					required: stmt.required
				}
			} else {
				blocks.m[stmt.name] = &BlockStack{
					layers: [BlockLayer{
						body:     stmt.body
						required: stmt.required
					}]
				}
			}
		}
		if stmt is Macro {
			if stmt.name !in macros.m {
				macros.m[stmt.name] = new_macro_definition(s, stmt)
			}
		}
	}
	if pe := parent_extends {
		s.eval_extends(pe) or {
			if err !is ExtendsExecuted {
				return err
			}
		}
		return ExtendsExecuted{}
	}
	for stmt in parent.compiled.ast.children {
		if stmt is Extends {
			continue
		}
		s.eval_stmt(stmt)!
	}
	return ExtendsExecuted{}
}

fn (mut s State) eval_block(block Block) ! {
	mut blocks := s.blocks
	mut bs := blocks.m[block.name] or {
		new_bs := &BlockStack{
			layers: [BlockLayer{
				body:     block.body
				required: block.required
			}]
		}
		blocks.m[block.name] = new_bs
		new_bs
	}
	if bs.layers.len == 1 && bs.layers[0].required {
		return err_at(.invalid_operation, "Required block '${block.name}' not found",
			block.span_)
	}
	body := if bs.layers.len == 0 { block.body } else { bs.layers[0].body }
	old_block := s.current_block
	s.current_block = block.name
	bs.index = 0
	s.push_scope()
	for stmt in body {
		s.eval_stmt(stmt) or {
			s.pop_scope()
			s.current_block = old_block
			return err
		}
	}
	s.pop_scope()
	s.current_block = old_block
}

fn is_template_not_found(err IError) bool {
	if kind := kind_of(err) {
		return kind == .template_not_found
	}
	return false
}

fn wrap_include_error(err IError, span Span, name string) IError {
	mut tmpl_name := name
	if e := as_error(err) {
		if e.name.len > 0 {
			tmpl_name = e.name
		}
	}
	mut e := err_at(.bad_include, 'error in "${tmpl_name}"', span)
	e.cause = err
	return e
}

fn (mut s State) eval_include(inc Include) ! {
	name_val := s.eval_expr(inc.name)!
	if name := name_val.as_string() {
		s.include_template(name) or {
			if is_template_not_found(err) {
				if inc.ignore_missing {
					return
				}
				return err
			}
			return wrap_include_error(err, inc.span_, name)
		}
		return
	}
	if items := name_val.iter() {
		mut last_err := ?IError(none)
		for item in items {
			name := item.as_string() or { item.str() }
			if name.len == 0 {
				continue
			}
			s.include_template(name) or {
				if is_template_not_found(err) {
					last_err = err
					continue
				}
				return wrap_include_error(err, inc.span_, name)
			}
			return
		}
		if inc.ignore_missing {
			return
		}
		if e := last_err {
			return e
		}
		return err_new(.template_not_found, 'tried to include one of multiple templates, none of which existed')
	}
	return err_new(.invalid_operation, 'include name must be a string')
}

fn (mut s State) include_template(name string) ! {
	resolved := s.env.join_template_path(name, s.name)
	tmpl := s.get_template(resolved)!
	s.depth++
	if s.depth > s.recursion_limit() || s.stack_exhausted() {
		return err_new(.invalid_operation, 'recursion limit exceeded')
	}
	mut scopes := s.scopes.clone()
	if scopes.len > 0 {
		scopes[scopes.len - 1] = &Scope{
			vars: scopes[scopes.len - 1].vars.clone()
		}
	}
	mut child := &State{
		env:                s.env
		name:               tmpl.compiled.name
		source:             tmpl.compiled.source
		auto_escape:        s.env.auto_escape_fn(tmpl.compiled.name)
		scopes:             scopes
		blocks:             s.blocks
		macros:             s.macros
		out:                s.out
		depth:              s.depth
		undefined_behavior: s.undefined_behavior
		temps:              s.temps
		fuel_tracker:       s.fuel_tracker
	}
	child.eval(tmpl.compiled.ast) or {
		s.depth--
		return err
	}
	s.depth--
}

fn import_name(expr Expr) string {
	if expr is Var {
		return expr.id
	}
	if expr is Const {
		if expr.kind == .string {
			return expr.string_value
		}
	}
	return ''
}

fn (mut s State) eval_import(imp Import) ! {
	path_val := s.eval_expr(imp.expr)!
	path := path_val.as_string() or {
		return err_new(.invalid_operation, 'import path must be a string')
	}
	resolved := s.env.join_template_path(path, s.name)
	tmpl := s.get_template(resolved)!
	module_val := s.create_module(tmpl.compiled)!
	alias := import_name(imp.name)
	if alias.len == 0 {
		return err_new(.invalid_operation, 'import alias must be a name')
	}
	s.set(alias, module_val)
}

fn (mut s State) eval_from_import(frm FromImport) ! {
	path_val := s.eval_expr(frm.expr)!
	path := path_val.as_string() or {
		return err_new(.invalid_operation, 'import path must be a string')
	}
	resolved := s.env.join_template_path(path, s.name)
	tmpl := s.get_template(resolved)!
	module_val := s.create_module(tmpl.compiled)!
	module_map := module_val.as_map() or { map[string]Value{} }
	for n in frm.names {
		name := import_name(n.name)
		if name.len == 0 {
			return err_new(.invalid_operation, 'import name must be an identifier')
		}
		mut alias := name
		if a := n.alias {
			an := import_name(a)
			if an.len > 0 {
				alias = an
			}
		}
		s.set(alias, module_map[name] or { Value.undefined() })
	}
}

fn (mut s State) create_module(tmpl &CompiledTemplate) !Value {
	mut module_state := &State{
		env:                s.env
		name:               tmpl.name
		source:             tmpl.source
		auto_escape:        s.env.auto_escape_fn(tmpl.name)
		scopes:             s.scopes.clone()
		blocks:             &BlockMap{}
		macros:             &MacroMap{}
		out:                new_output()
		depth:              s.depth
		undefined_behavior: s.undefined_behavior
		temps:              s.temps
		fuel_tracker:       s.fuel_tracker
	}
	module_state.push_scope()
	captured := module_state.eval(tmpl.ast)!
	mut values := map[string]Value{}
	for k, v in module_state.scopes[module_state.scopes.len - 1].vars {
		if !k.starts_with('_') {
			values[k] = v
		}
	}
	for name, def in module_state.macros.m {
		if !name.starts_with('_') {
			values[name] = Value.from_object(new_macro_callable_from_definition(def, Value.undefined()))
		}
	}
	return Value.from_object(&ModuleObject{
		values:   values
		captured: captured
	})
}

struct ModuleObject {
	ObjectBase
	values   map[string]Value
	captured string
}

fn (m &ModuleObject) get_attr(name string) Value {
	return m.values[name] or { Value.undefined() }
}

fn (m &ModuleObject) to_map() ?map[string]Value {
	return m.values
}

fn (m &ModuleObject) keys() ?[]string {
	return value_sorted_keys(m.values)
}

fn (m &ModuleObject) to_str() string {
	return m.captured
}

fn (mut s State) eval_filter_block(block FilterBlock) ! {
	old := s.begin_capture()
	old_escape := s.auto_escape
	for stmt in block.body {
		s.eval_stmt(stmt) or {
			s.end_capture(old)
			return err
		}
	}
	captured := s.end_capture(old)
	captured_val := if old_escape.is_none() {
		Value.from_string(captured)
	} else {
		Value.from_safe_string(captured)
	}
	result := s.apply_filter_expr(block.filter, captured_val)!
	s.write_value(result)!
}

fn (mut s State) eval_auto_escape(ae AutoEscapeNode) ! {
	val := s.eval_expr(ae.enabled)!
	old_escape := s.auto_escape
	if b := val.as_bool() {
		if b {
			s.auto_escape = if old_escape.is_none() { auto_escape_html } else { old_escape }
		} else {
			s.auto_escape = auto_escape_none
		}
	} else if str := val.as_string() {
		s.auto_escape = match str {
			'html' {
				auto_escape_html
			}
			'json' {
				auto_escape_json
			}
			'none' {
				auto_escape_none
			}
			else {
				return err_at(.invalid_operation, 'invalid value to autoescape tag', ae.span_)
			}
		}
	} else {
		return err_at(.invalid_operation, 'invalid value to autoescape tag', ae.span_)
	}
	s.eval_body(ae.body) or {
		s.auto_escape = old_escape
		return err
	}
	s.auto_escape = old_escape
}

fn (mut s State) eval_call_block(cb CallBlock) ! {
	call_expr := cb.call
	mut def := ?&MacroDefinition(none)
	if call_expr.expr is Var {
		if m := s.macros.m[call_expr.expr.id] {
			def = m
		}
	}
	if def == none {
		expr := s.eval_expr(call_expr.expr)!
		if o := expr.obj {
			if o is MacroCallable {
				def = &MacroDefinition{
					macro:  o.macro
					state:  o.state
					scopes: o.scopes.clone()
				}
			}
		}
	}
	macro_def := def or { return err_new(.invalid_operation, 'call block requires a macro') }
	if !macro_uses_caller(macro_def.macro) {
		return err_new(.invalid_operation, 'caller is not allowed')
	}
	caller := &CallerCallable{
		state: s
		body:  cb.macro_decl.body
		args:  cb.macro_decl.args
	}
	args, kwargs := s.eval_call_args(call_expr.args)!
	m := new_macro_callable_from_definition(macro_def, Value.from_object(caller))
	result := m.call(args, kwargs)!
	s.write_value(result)!
}

// CallerCallable is `caller()` inside a macro invoked through a call block.
struct CallerCallable {
	ObjectBase
	state &State
	body  []Stmt
	args  []Expr
}

fn (c &CallerCallable) is_callable() bool {
	return true
}

fn (c &CallerCallable) get_attr(name string) Value {
	match name {
		'name' {
			return Value.from_string('caller')
		}
		'arguments' {
			mut names := []Value{}
			for arg in c.args {
				if arg is Var {
					names << Value.from_string(arg.id)
				} else {
					names << Value.undefined()
				}
			}
			return Value.from_seq(names)
		}
		'caller' {
			return Value.from_bool(false)
		}
		else {
			return Value.undefined()
		}
	}
}

fn (c &CallerCallable) to_str() string {
	return '<macro caller>'
}

fn (c &CallerCallable) call(args []Value, _ map[string]Value) !Value {
	mut st := unsafe { c.state }
	st.push_scope()
	defer {
		st.pop_scope()
	}
	for i, arg in c.args {
		if arg is Var {
			st.set(arg.id, if i < args.len { args[i] } else { Value.undefined() })
		}
	}
	old := st.begin_capture()
	for stmt in c.body {
		st.eval_stmt(stmt) or {
			st.end_capture(old)
			return err
		}
	}
	return Value.from_safe_string(st.end_capture(old))
}

fn (mut s State) write_value(val Value) ! {
	text := s.format_value(val, true)!
	s.write_str(text)
}

fn (mut s State) format_value(val Value, strict_undefined bool) !string {
	if val.is_undefined() {
		if strict_undefined && s.is_strict_or_semi_strict() && !val.is_silent_undefined() {
			return err_new(.undefined_var, 'undefined value')
		}
		return ''
	}
	if formatter := s.env.formatter {
		escape := if s.auto_escape.is_html() { EscapeFn(html_escape) } else { EscapeFn(identity) }
		return formatter(mut s, val, escape)
	}
	if val.is_safe() {
		return val.str()
	}
	match s.auto_escape.kind {
		.none {
			return val.str()
		}
		.html {
			return html_escape(val.str())
		}
		.json {
			return val.to_json('', false)
		}
		.custom {
			return err_new(.invalid_operation, "Default formatter does not know how to format to custom format '${s.auto_escape.name}'")
		}
	}
}

fn identity(s string) string {
	return s
}

fn (mut s State) eval_expr(expr Expr) !Value {
	return s.eval_expr_inner(expr) or {
		if s.env.debug {
			return s.attach_expr_error_info(err, expr)
		}
		return err
	}
}

fn (mut s State) eval_opt_expr(expr ?Expr) !Value {
	if e := expr {
		return s.eval_expr(e)
	}
	return Value.undefined()
}

fn (mut s State) eval_expr_inner(expr Expr) !Value {
	s.consume_fuel()!
	match expr {
		Const {
			return eval_const(expr)
		}
		Var {
			return s.lookup(expr.id)
		}
		UnaryOp {
			return s.eval_unary_op(expr)
		}
		BinOp {
			return s.eval_bin_op(expr)
		}
		Compare {
			return s.eval_compare(expr)
		}
		IfExpr {
			return s.eval_if_expr(expr)
		}
		Filter {
			val := s.eval_opt_expr(expr.expr)!
			return s.apply_filter_call_args(expr.name, val, expr.args)
		}
		Test {
			return s.eval_test(expr)
		}
		GetAttr {
			return s.eval_get_attr(expr)
		}
		GetItem {
			return s.eval_get_item(expr)
		}
		Call {
			return s.eval_call(expr)
		}
		List {
			return Value.from_seq(s.eval_exprs(expr.items)!)
		}
		Tuple {
			return Value.from_tuple(s.eval_exprs(expr.items)!)
		}
		Map {
			return s.eval_map(expr)
		}
		Slice {
			return s.eval_slice(expr)
		}
		else {
			return error('unsupported expression type')
		}
	}
}

fn eval_const(c Const) Value {
	return match c.kind {
		.none { Value.from_none() }
		.bool_ { Value.from_bool(c.bool_value) }
		.string { Value.from_string(c.string_value) }
		.int_ { int_const_value(c) }
		.float_ { Value.from_float(c.float_value) }
		.big { Value.from_big_int(c.big_value) }
	}
}

// int_const_value promotes decimal literals that overflow i64 to big integers.
fn int_const_value(c Const) Value {
	digits := c.big_value
	if digits.len >= 19 && digits.bytes().all(it.is_digit()) {
		trimmed := digits.trim_left('0')
		if trimmed != c.int_value.str() && trimmed.len > 0 {
			return Value.from_big_int(trimmed)
		}
	}
	return Value.from_int(c.int_value)
}

fn (mut s State) eval_exprs(exprs []Expr) ![]Value {
	mut items := []Value{cap: exprs.len}
	for e in exprs {
		items << s.eval_expr(e)!
	}
	return items
}

fn (mut s State) eval_unary_op(op UnaryOp) !Value {
	val := s.eval_expr(op.expr)!
	match op.op {
		.not {
			truthy := s.is_true(val) or { return wrap_eval_error(err, op.span_) }
			return Value.from_bool(!truthy)
		}
		.neg {
			return val.neg() or { return wrap_eval_error(err, op.span_) }
		}
	}
}

fn cannot_compare(left Value, right Value, span Span) IError {
	return err_at(.invalid_operation, 'cannot compare ${left.kind} and ${right.kind}',
		span)
}

fn (mut s State) eval_bin_op(op BinOp) !Value {
	if op.op == .sc_and || op.op == .sc_or {
		left := s.eval_expr(op.left)!
		truthy := s.is_true(left) or { return wrap_eval_error(err, op.span_) }
		if (op.op == .sc_and && !truthy) || (op.op == .sc_or && truthy) {
			return left
		}
		return s.eval_expr(op.right)
	}
	left := s.eval_expr(op.left)!
	right := s.eval_expr(op.right)!
	span := op.span_
	match op.op {
		.eq {
			return Value.from_bool(left.equal(right))
		}
		.ne {
			return Value.from_bool(!left.equal(right))
		}
		.lt, .lte, .gt, .gte {
			c := left.compare(right) or { return cannot_compare(left, right, span) }
			return Value.from_bool(match op.op {
				.lt { c < 0 }
				.lte { c <= 0 }
				.gt { c > 0 }
				else { c >= 0 }
			})
		}
		.add {
			return left.add(right) or { return wrap_eval_error(err, span) }
		}
		.sub {
			return left.sub(right) or { return wrap_eval_error(err, span) }
		}
		.mul {
			return left.mul(right) or { return wrap_eval_error(err, span) }
		}
		.div {
			return left.div(right) or { return wrap_eval_error(err, span) }
		}
		.floor_div {
			return left.floor_div(right) or { return wrap_eval_error(err, span) }
		}
		.rem {
			return left.rem(right) or { return wrap_eval_error(err, span) }
		}
		.pow {
			return left.pow(right) or { return wrap_eval_error(err, span) }
		}
		.concat {
			return left.concat(right)
		}
		.in_ {
			s.assert_iterable(right) or { return wrap_eval_error(err, span) }
			return Value.from_bool(right.contains(left))
		}
		else {
			return err_at(.invalid_operation, 'unknown binary operator', span)
		}
	}
}

fn (mut s State) eval_compare(c Compare) !Value {
	mut left := s.eval_expr(c.expr)!
	for op in c.ops {
		right := s.eval_expr(op.expr)!
		if !s.eval_compare_op(op.op, left, right, c.span_)! {
			return Value.from_bool(false)
		}
		left = right
	}
	return Value.from_bool(true)
}

fn (mut s State) eval_compare_op(op CompareOpKind, left Value, right Value, span Span) !bool {
	match op {
		.eq {
			return left.equal(right)
		}
		.ne {
			return !left.equal(right)
		}
		.lt, .lte, .gt, .gte {
			c := left.compare(right) or { return cannot_compare(left, right, span) }
			return match op {
				.lt { c < 0 }
				.lte { c <= 0 }
				.gt { c > 0 }
				else { c >= 0 }
			}
		}
		.in_, .not_in {
			s.assert_iterable(right) or { return wrap_eval_error(err, span) }
			contains := right.contains(left)
			return if op == .not_in { !contains } else { contains }
		}
	}
}

fn (mut s State) eval_if_expr(ie IfExpr) !Value {
	cond := s.eval_expr(ie.test_expr)!
	truthy := s.is_true(cond) or { return wrap_eval_error(err, ie.span_) }
	if truthy {
		return s.eval_expr(ie.true_expr)
	}
	if f := ie.false_expr {
		return s.eval_expr(f)
	}
	return Value.silent_undefined()
}

fn (mut s State) eval_test(test Test) !Value {
	val := s.eval_expr(test.expr)!
	mut args := []Value{}
	for arg in test.args {
		if arg.kind == .pos {
			args << s.eval_expr(arg.value)!
		}
	}
	t := s.env.get_test(test.name) or { return err_at(.unknown_test, test.name, test.span_) }
	return Value.from_bool(t(mut s, val, args)!)
}

fn (mut s State) eval_get_attr(ga GetAttr) !Value {
	val := s.eval_expr(ga.expr)!
	if val.is_undefined() {
		return s.handle_undefined(true) or { return wrap_eval_error(err, ga.span_) }
	}
	return val.get_attr(ga.name)
}

fn (mut s State) eval_get_item(gi GetItem) !Value {
	val := s.eval_expr(gi.expr)!
	if val.is_undefined() {
		return s.handle_undefined(true) or { return wrap_eval_error(err, gi.span_) }
	}
	key := s.eval_expr(gi.subscript_expr)!
	return val.get_item(key)
}

fn (mut s State) eval_call(call Call) !Value {
	if call.expr is Var {
		id := call.expr.id
		if id == 'super' {
			return s.eval_super(call.span_)
		}
		if id == 'loop' {
			if recurse := s.loop_recurse {
				if call.args.len != 1 {
					return err_new(.invalid_operation, 'loop() takes exactly 1 argument')
				}
				arg := s.eval_expr(call.args[0].value)!
				return Value.from_safe_string(s.run_loop_recurse(recurse, arg)!)
			}
		}
		if def := s.macros.m[id] {
			args, kwargs := s.eval_call_args(call.args)!
			return new_macro_callable_from_definition(def, Value.undefined()).call(args,
				kwargs)
		}
		if f := s.env.get_function(id) {
			args, kwargs := s.eval_call_args(call.args)!
			return f(mut s, args, kwargs)
		}
		val := s.lookup(id)
		if o := val.obj {
			if o.is_callable() {
				args, kwargs := s.eval_call_args(call.args)!
				return o.call(args, kwargs)
			}
		}
	}
	if call.expr is GetAttr {
		return s.eval_method_call(call, call.expr)
	}
	expr := s.eval_expr(call.expr)!
	args, kwargs := s.eval_call_args(call.args)!
	return s.call_value(expr, args, kwargs, call.span_)
}

fn (mut s State) eval_method_call(call Call, ga GetAttr) !Value {
	obj := s.eval_expr(ga.expr)!
	args, kwargs := s.eval_call_args(call.args)!
	if o := obj.obj {
		if result := o.call_method(ga.name, args, kwargs) {
			return result
		} else {
			if !value_is_unknown_method(err) {
				return err
			}
		}
	}
	if cb := s.env.unknown_method {
		if result := cb(mut s, obj, ga.name, args, kwargs) {
			return result
		} else {
			if !value_is_unknown_method(err) {
				return err
			}
		}
	}
	attr := obj.get_attr(ga.name)
	if attr.is_callable() {
		return s.call_value(attr, args, kwargs, call.span_)
	}
	return err_at(.unknown_method, '${obj.kind} has no method named ${ga.name}', call.span_)
}

fn (mut s State) call_value(val Value, args []Value, kwargs map[string]Value, span Span) !Value {
	if o := val.obj {
		if o.is_callable() {
			return o.call(args, kwargs)
		}
	}
	return err_at(.unknown_function, 'unknown callable', span)
}

fn (mut s State) eval_super(span Span) !Value {
	if s.current_block.len == 0 {
		return err_at(.invalid_operation, 'super() can only be used inside a block', span)
	}
	mut bs := s.blocks.m[s.current_block] or {
		return err_at(.invalid_operation, 'no parent block exists', span)
	}
	if bs.index + 1 >= bs.layers.len {
		return err_at(.invalid_operation, 'no parent block exists', span)
	}
	bs.index++
	defer {
		bs.index--
	}
	old := s.begin_capture()
	s.push_scope()
	for stmt in bs.layers[bs.index].body {
		s.eval_stmt(stmt) or {
			s.pop_scope()
			s.end_capture(old)
			mut e := err_at(.eval_block, 'error in super block', span)
			e.cause = err
			return e
		}
	}
	s.pop_scope()
	return Value.from_safe_string(s.end_capture(old))
}

fn (mut s State) eval_call_args(call_args []CallArg) !([]Value, map[string]Value) {
	mut args := []Value{}
	mut kwargs := map[string]Value{}
	for arg in call_args {
		val := s.eval_expr(arg.value)!
		match arg.kind {
			.pos {
				args << val
			}
			.kwarg {
				kwargs[arg.name] = val
			}
			.pos_splat {
				items := val.iter() or {
					return err_new(.invalid_operation, 'cannot unpack non-iterable')
				}
				args << items
			}
			.kwarg_splat {
				m := val.as_map() or { return err_new(.invalid_operation, 'cannot unpack non-map') }
				for k, v in m {
					kwargs[k] = v
				}
			}
		}
	}
	return args, kwargs
}

fn (mut s State) eval_map(m Map) !Value {
	mut result := map[string]Value{}
	for i, key_expr in m.keys {
		key := s.eval_expr(key_expr)!
		val := s.eval_expr(m.values[i])!
		key_str := key.as_string() or { key.str() }
		result[key_str] = val
	}
	return Value.from_map(result)
}

fn (mut s State) eval_slice(sl Slice) !Value {
	val := s.eval_expr(sl.expr)!
	mut start := ?i64(none)
	mut stop := ?i64(none)
	mut step := i64(1)
	if e := sl.start {
		v := s.eval_expr(e)!
		if i := v.as_int() {
			start = i
		}
	}
	if e := sl.stop {
		v := s.eval_expr(e)!
		if i := v.as_int() {
			stop = i
		}
	}
	if e := sl.step {
		v := s.eval_expr(e)!
		if i := v.as_int() {
			step = i
		}
	}
	return slice_value(val, start, stop, step)
}

fn slice_value(val Value, start ?i64, stop ?i64, step i64) !Value {
	if step == 0 {
		return error('slice step cannot be zero')
	}
	if items := val.as_slice() {
		result := slice_indices(items.len, start, stop, step).map(items[it])
		return if val.is_tuple() { Value.from_tuple(result) } else { Value.from_seq(result) }
	}
	if str := val.as_string() {
		runes := str.runes()
		result := slice_indices(runes.len, start, stop, step).map(runes[it]).string()
		return if val.is_safe() {
			Value.from_safe_string(result)
		} else {
			Value.from_string(result)
		}
	}
	return error('cannot slice ${val.kind}')
}

fn normalize_index(idx i64, length i64) i64 {
	return if idx < 0 { length + idx } else { idx }
}

fn slice_indices(n int, start ?i64, stop ?i64, step i64) []int {
	length := i64(n)
	mut result := []int{}
	if step > 0 {
		mut s := if v := start { normalize_index(v, length) } else { 0 }
		mut e := if v := stop { normalize_index(v, length) } else { length }
		if s < 0 {
			s = 0
		}
		if e > length {
			e = length
		}
		for i := s; i < e; i += step {
			result << int(i)
		}
	} else {
		mut s := if v := start { normalize_index(v, length) } else { length - 1 }
		mut e := if v := stop { normalize_index(v, length) } else { -1 }
		if s >= length {
			s = length - 1
		}
		if e < -1 {
			e = -1
		}
		for i := s; i > e; i += step {
			result << int(i)
		}
	}
	return result
}

// apply_filter_expr applies a filter chain from `{% filter %}` / `{% set %}` blocks.
fn (mut s State) apply_filter_expr(filter_expr Expr, val Value) !Value {
	match filter_expr {
		Filter {
			mut input := val
			if inner := filter_expr.expr {
				input = s.apply_filter_expr(inner, val)!
			}
			return s.apply_filter_call_args(filter_expr.name, input, filter_expr.args)
		}
		Var {
			return s.apply_filter_call_args(filter_expr.id, val, []CallArg{})
		}
		else {
			return error('invalid filter expression')
		}
	}
}

fn (mut s State) apply_filter_call_args(name string, val Value, call_args []CallArg) !Value {
	f := s.env.get_filter(name) or { return err_new(.unknown_filter, name) }
	args, kwargs := s.eval_call_args(call_args)!
	return f(mut s, val, args, kwargs)
}
