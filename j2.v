// j2 is a small, embeddable Jinja-compatible template engine.
module j2

import os

pub enum AutoEscapeKind {
	none
	html
	json
	custom
}

// AutoEscape determines the auto-escaping strategy of a template.
pub struct AutoEscape {
pub:
	kind AutoEscapeKind
	name string
}

pub const auto_escape_none = AutoEscape{
	kind: .none
}
pub const auto_escape_html = AutoEscape{
	kind: .html
}
pub const auto_escape_json = AutoEscape{
	kind: .json
}

// auto_escape_custom enables a custom escape mode that requires a formatter.
pub fn auto_escape_custom(name string) AutoEscape {
	return AutoEscape{
		kind: .custom
		name: name
	}
}

pub fn (a AutoEscape) is_none() bool {
	return a.kind == .none
}

pub fn (a AutoEscape) is_html() bool {
	return a.kind == .html
}

pub fn (a AutoEscape) is_json() bool {
	return a.kind == .json
}

pub fn (a AutoEscape) is_custom() bool {
	return a.kind == .custom
}

const ignored_auto_escape_suffixes = ['.j2', '.jinja2', '.jinja']

// default_auto_escape enables HTML escaping for html/htm/xml and JSON escaping
// for json/json5/js/yaml/yml templates. Jinja suffixes are ignored.
pub fn default_auto_escape(template_name string) AutoEscape {
	mut name := template_name
	for ext in ignored_auto_escape_suffixes {
		if name.ends_with(ext) {
			name = name[..name.len - ext.len]
			break
		}
	}
	dot := name.last_index('.') or { return auto_escape_none }
	if dot + 1 >= name.len {
		return auto_escape_none
	}
	return match name[dot + 1..] {
		'html', 'htm', 'xml' { auto_escape_html }
		'json', 'json5', 'js', 'yaml', 'yml' { auto_escape_json }
		else { auto_escape_none }
	}
}

fn no_auto_escape(_ string) AutoEscape {
	return auto_escape_none
}

pub type FilterFn = fn (mut state State, val Value, args []Value, kwargs map[string]Value) !Value

pub type TestFn = fn (mut state State, val Value, args []Value) !bool

pub type FunctionFn = fn (mut state State, args []Value, kwargs map[string]Value) !Value

pub type LoaderFn = fn (name string) !string

pub type PathJoinFn = fn (name string, parent string) string

pub type UnknownMethodFn = fn (mut state State, val Value, method string, args []Value, kwargs map[string]Value) !Value

pub type AutoEscapeFn = fn (name string) AutoEscape

pub type EscapeFn = fn (s string) string

pub type FormatterFn = fn (mut state State, val Value, escape EscapeFn) string

struct CompiledTemplate {
	name   string
	source string
	ast    TemplateNode
}

// Environment holds the engine configuration and the loaded templates.
@[heap]
pub struct Environment {
mut:
	templates          map[string]&CompiledTemplate
	filters            map[string]FilterFn
	tests              map[string]TestFn
	globals            map[string]Value
	functions          map[string]FunctionFn
	loader             ?LoaderFn
	auto_escape_fn     AutoEscapeFn = default_auto_escape
	path_join          ?PathJoinFn
	unknown_method     ?UnknownMethodFn
	syntax_config      SyntaxConfig
	ws_config          WhitespaceConfig
	undefined_behavior UndefinedBehavior = .lenient
	recursion_limit    int               = max_recursion
	debug              bool
	formatter          ?FormatterFn
	fuel               ?u64
}

// new_environment creates an environment with the default filters, tests,
// functions and the extension based auto-escape callback.
pub fn new_environment() &Environment {
	mut env := &Environment{
		syntax_config: default_syntax()
		ws_config:     default_whitespace()
	}
	register_default_filters(mut env)
	register_default_tests(mut env)
	register_default_functions(mut env)
	return env
}

// empty_environment creates an environment without filters, tests, globals
// or default auto-escaping.
pub fn empty_environment() &Environment {
	return &Environment{
		auto_escape_fn: no_auto_escape
		syntax_config:  default_syntax()
		ws_config:      default_whitespace()
	}
}

fn syntax_error(err IError, name string) IError {
	if err is ParseError {
		mut e := new_error(.syntax, err.detail)
		e.name = if err.name.len > 0 { err.name } else { name }
		e.span = Span{
			start_line: err.line
			end_line:   err.line
		}
		return e
	}
	if _ := as_error(err) {
		return err
	}
	mut e := new_error(.syntax, err.msg())
	e.name = name
	return e
}

fn (env &Environment) compile(name string, source string) !&CompiledTemplate {
	ast := parse(source, name, env.syntax_config, env.ws_config) or {
		return syntax_error(err, name)
	}
	return &CompiledTemplate{
		name:   name
		source: source
		ast:    ast
	}
}

// add_template parses and stores a template; syntax errors are returned.
pub fn (mut env Environment) add_template(name string, source string) ! {
	env.templates[name] = env.compile(name, source)!
}

// get_template fetches a loaded template, invoking the loader when needed.
pub fn (mut env Environment) get_template(name string) !&Template {
	if compiled := env.templates[name] {
		return &Template{
			env:      env
			compiled: compiled
		}
	}
	if loader := env.loader {
		source := loader(name) or {
			if kind := kind_of(err) {
				if kind == .template_not_found {
					return err
				}
			}
			return error('loader error for "${name}": ${err.msg()}')
		}
		env.add_template(name, source)!
		return &Template{
			env:      env
			compiled: env.templates[name] or { return new_error(.template_not_found, name) }
		}
	}
	return new_error(.template_not_found, name)
}

// template_from_string creates a template named `<string>` without storing it.
pub fn (env &Environment) template_from_string(source string) !&Template {
	return env.template_from_named_string('<string>', source)
}

pub fn (env &Environment) template_from_named_string(name string, source string) !&Template {
	return &Template{
		env:      env
		compiled: env.compile(name, source)!
	}
}

pub fn (mut env Environment) set_loader(loader LoaderFn) {
	env.loader = loader
}

// path_loader returns a loader that reads templates relative to a directory.
pub fn path_loader(dir string) LoaderFn {
	return fn [dir] (name string) !string {
		for segment in name.split('/') {
			if segment == '..' || segment.contains('\\') {
				return new_error(.template_not_found, name)
			}
		}
		path := os.join_path(dir, name)
		if !os.is_file(path) {
			return new_error(.template_not_found, name)
		}
		return os.read_file(path)!
	}
}

pub fn (mut env Environment) remove_template(name string) {
	env.templates.delete(name)
}

pub fn (mut env Environment) clear_templates() {
	env.templates = map[string]&CompiledTemplate{}
}

// templates returns a snapshot of the loaded templates by name.
pub fn (env &Environment) templates() map[string]&Template {
	mut result := map[string]&Template{}
	for name, compiled in env.templates {
		result[name] = &Template{
			env:      env
			compiled: compiled
		}
	}
	return result
}

pub fn (mut env Environment) add_filter(name string, f FilterFn) {
	env.filters[name] = f
}

pub fn (mut env Environment) add_test(name string, f TestFn) {
	env.tests[name] = f
}

// add_function registers a global function; functions share the namespace with globals.
pub fn (mut env Environment) add_function(name string, f FunctionFn) {
	env.functions[name] = f
}

pub fn (mut env Environment) add_global(name string, v Value) {
	env.globals[name] = v
}

pub fn (mut env Environment) set_auto_escape_func(f AutoEscapeFn) {
	env.auto_escape_fn = f
}

// set_path_join_callback resolves relative include/extends/import names.
pub fn (mut env Environment) set_path_join_callback(f PathJoinFn) {
	env.path_join = f
}

// set_unknown_method_callback is invoked for methods not implemented by a
// value, before callable attribute lookup.
pub fn (mut env Environment) set_unknown_method_callback(f UnknownMethodFn) {
	env.unknown_method = f
}

pub fn (mut env Environment) set_syntax(config SyntaxConfig) {
	env.syntax_config = config
}

pub fn (mut env Environment) set_whitespace(config WhitespaceConfig) {
	env.ws_config = config
}

pub fn (mut env Environment) set_undefined_behavior(behavior UndefinedBehavior) {
	env.undefined_behavior = behavior
}

pub fn (env &Environment) undefined_behavior() UndefinedBehavior {
	return env.undefined_behavior
}

// set_recursion_limit is capped at the default maximum of 500.
pub fn (mut env Environment) set_recursion_limit(limit int) {
	env.recursion_limit = if limit < 0 {
		0
	} else if limit > max_recursion {
		max_recursion
	} else {
		limit
	}
}

pub fn (env &Environment) recursion_limit() int {
	return env.recursion_limit
}

// set_debug attaches template name, source and referenced locals to errors.
pub fn (mut env Environment) set_debug(enabled bool) {
	env.debug = enabled
}

// set_fuel limits the number of evaluation steps; none disables tracking.
pub fn (mut env Environment) set_fuel(fuel ?u64) {
	env.fuel = fuel
}

pub fn (env &Environment) fuel() ?u64 {
	return env.fuel
}

pub fn (mut env Environment) set_formatter(f FormatterFn) {
	env.formatter = f
}

fn (env &Environment) get_filter(name string) ?FilterFn {
	return env.filters[name] or { return none }
}

fn (env &Environment) get_test(name string) ?TestFn {
	return env.tests[name] or { return none }
}

fn (env &Environment) get_function(name string) ?FunctionFn {
	return env.functions[name] or { return none }
}

fn (env &Environment) get_global(name string) ?Value {
	return env.globals[name] or { return none }
}

fn (env &Environment) join_template_path(name string, parent string) string {
	if join := env.path_join {
		return join(name, parent)
	}
	return name
}

// escape_html escapes `<`, `>`, `&`, `"`, `'` and `/`.
pub fn escape_html(s string) string {
	return html_escape(s)
}

// Template is a compiled template bound to its environment.
pub struct Template {
	env      &Environment
	compiled &CompiledTemplate
}

pub fn (t &Template) name() string {
	return t.compiled.name
}

pub fn (t &Template) source() string {
	return t.compiled.source
}

// render renders the template with a context value (usually a map).
pub fn (t &Template) render(ctx Value) !string {
	mut state := new_state(t.env, t.compiled.name, t.compiled.source, ctx)
	return state.eval(t.compiled.ast)
}

// render_map renders the template with a map context.
pub fn (t &Template) render_map(ctx map[string]Value) !string {
	return t.render(Value.from_map(ctx))
}

// eval_to_state evaluates the template and returns the state for rendering
// blocks, calling macros or inspecting exports.
pub fn (t &Template) eval_to_state(ctx Value) !&State {
	mut state := new_state(t.env, t.compiled.name, t.compiled.source, ctx)
	state.eval(t.compiled.ast)!
	return state
}

// render_to_write renders the template into the given writer.
pub fn (t &Template) render_to_write(ctx Value, mut w os.File) ! {
	out := t.render(ctx)!
	w.write_string(out)!
}
