module j2

pub enum ErrorKind {
	syntax
	undefined_var
	unknown_filter
	unknown_test
	unknown_function
	invalid_operation
	template_not_found
	bad_escape
	unknown_block
	missing_argument
	too_many_arguments
	bad_include
	out_of_fuel
	eval_block
	unknown_method
}

pub fn (kind ErrorKind) str() string {
	return match kind {
		.syntax { 'syntax error' }
		.undefined_var { 'undefined variable' }
		.unknown_filter { 'unknown filter' }
		.unknown_test { 'unknown test' }
		.unknown_function { 'unknown function' }
		.invalid_operation { 'invalid operation' }
		.template_not_found { 'template not found' }
		.bad_escape { 'bad escape' }
		.unknown_block { 'unknown block' }
		.missing_argument { 'missing argument' }
		.too_many_arguments { 'too many arguments' }
		.bad_include { 'bad include' }
		.out_of_fuel { 'out of fuel' }
		.eval_block { 'could not render block' }
		.unknown_method { 'unknown method' }
	}
}

// DebugInfo carries the template source and the repr of referenced locals.
pub struct DebugInfo {
pub:
	template_source   string
	referenced_locals map[string]string
}

pub struct J2Error {
pub mut:
	kind       ErrorKind
	message    string
	span       ?Span
	name       string
	source     string
	debug_info ?DebugInfo
	cause      ?IError
}

pub fn (err &J2Error) code() int {
	return 0
}

fn new_error(kind ErrorKind, message string) &J2Error {
	return &J2Error{
		kind:    kind
		message: message
	}
}

pub fn (err &J2Error) msg() string {
	if err.name.len > 0 {
		if span := err.span {
			return '${err.kind}: ${err.message} (at ${err.name} line ${span.start_line})'
		}
	}
	if span := err.span {
		return '${err.kind}: ${err.message} (at line ${span.start_line})'
	}
	return '${err.kind}: ${err.message}'
}

// detail renders the error together with its debug info and cause chain.
pub fn (err &J2Error) detail() string {
	mut out := err.msg()
	if info := err.debug_info {
		if info.referenced_locals.len > 0 {
			mut keys := info.referenced_locals.keys()
			keys.sort()
			out += '\nReferenced variables: {'
			for k in keys {
				out += '\n    ${k}: ${info.referenced_locals[k]},'
			}
			out += '\n}'
		}
	}
	if cause := err.cause {
		if c := as_error(cause) {
			out += '\ncaused by: ' + c.detail()
		} else {
			out += '\ncaused by: ' + cause.msg()
		}
	}
	return out
}

fn (mut err J2Error) with_span(span Span) &J2Error {
	err.span = span
	return unsafe { &err }
}

fn (mut err J2Error) with_name(name string) &J2Error {
	err.name = name
	return unsafe { &err }
}

fn (mut err J2Error) with_source(source string) &J2Error {
	err.source = source
	return unsafe { &err }
}

fn (mut err J2Error) with_debug_info(info DebugInfo) &J2Error {
	err.debug_info = info
	return unsafe { &err }
}

fn (mut err J2Error) with_cause(cause IError) &J2Error {
	err.cause = cause
	return unsafe { &err }
}

// as_error returns the engine error behind an IError, allowing in-place updates.
fn as_error(err IError) ?&J2Error {
	if err is J2Error {
		return unsafe { &J2Error(err) }
	}
	return none
}

pub fn kind_of(err IError) ?ErrorKind {
	if e := as_error(err) {
		return e.kind
	}
	return none
}
