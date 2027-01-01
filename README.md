# Jinja2-compatible Runtime Templating Engine for V

**J2** is an embeddable runtime templating engine for V with
[Python's Jinja2](https://jinja.palletsprojects.com/en/stable/) syntax.

This module is a port of the
[Minijinja](https://github.com/mitsuhiko/minijinja)'s
Go implementation originally made using AI.

The test suite confirms the correctness of the port's operation and
its feature parity with the original implementation, see Testing
below.

> [!Note]
> Breaking changes to the public API are possible.
> The stable API will be released as version 1.0.

## Quick start

```v
module main

import j2

fn main() {
	mut env := j2.new_environment()
	template := env.template_from_string('Hello {{ name }}!')!
	println(template.render_map({
		'name': j2.Value.from_string('Ada')
	})!)
}
```

Output: `Hello Ada!`

`new_environment()` registers the standard filters, tests, and functions, and
enables auto-escaping based on the template name extension.
`empty_environment()` creates an environment without that set.

A template can be stored by name and retrieved later:

```v
env.add_template('hello.txt', 'Hello {{ name }}!')!
template := env.get_template('hello.txt')!
```

The context is a `j2.Value`. `render_map` is convenient for an
ordinary set of variables. Nested fields are available through dots and square
brackets.

```v
ctx := {
	'user': j2.Value.from_map({
		'name': j2.Value.from_string('Ada')
	})
	'items': j2.Value.from_seq([
		j2.Value.from_string('lexer'),
		j2.Value.from_string('parser'),
	])
}
template.render_map(ctx)!
```

```jinja
{{ user.name }} likes {{ items[0] }}.
```

## Values

`j2.Value` describes the dynamic values used by templates. Values are created
with its static methods.

| Constructor | Template value |
| --- | --- |
| `j2.Value.from_string(s)` | string |
| `j2.Value.from_safe_string(s)` | string that auto-escaping will not process
again |
| `j2.Value.from_int(n)` | integer |
| `j2.Value.from_float(n)` | floating-point number |
| `j2.Value.from_bool(b)` | `True` or `False` |
| `j2.Value.from_none()` | `none` |
| `j2.Value.undefined()` | missing value |
| `j2.Value.from_seq(items)` | list |
| `j2.Value.from_tuple(items)` | tuple |
| `j2.Value.from_map(fields)` | dictionary |
| `j2.Value.from_object(obj)` | object with attribute access |

Booleans print as `True` and `False`. An empty string, zero, an empty list, an
empty dictionary, `none`, and `undefined` are false.

## Control structures

```jinja
{% if user.active %}
  {{ user.name|upper }}
{% elif user.name %}
  {{ user.name }}
{% else %}
  anonymous
{% endif %}

{% for item in items if item != "skip" %}
  {{ loop.index }}: {{ item }}{% if not loop.last %}, {% endif %}
{% else %}
  nothing
{% endfor %}

{% set total = items|length %}
{{ total }}
```

Also available are `with`, `set`, the ternary expression `{{ a if cond else b
}}`, slices, dictionaries, tuples, and the operators `and`, `or`, `not`, `in`,
and `is`.

## Filters, tests, and functions

A filter is applied with `|`:

```jinja
{{ "ada"|upper }}
{{ items|join(", ") }}
{{ missing|default("guest") }}
{{ user|tojson }}
```

A test is applied with `is`:

```jinja
{{ name is defined }}
{{ n is even }}
{{ s is startingwith("A") }}
```

The standard environment includes the functions `range`, `dict`, `cycler`,
`joiner`, `namespace`, `debug`, and `lipsum`.

```jinja
{% for n in range(3) %}{{ n }}{% endfor %}
{% set ns = namespace(count=0) %}
```

Filters: `upper`, `lower`, `capitalize`, `title`, `trim`, `replace`, `format`,
`default` (`d`), `safe`, `escape` (`e`), `string`, `bool`, `split`, `lines`,
`length` (`count`), `first`, `last`, `reverse`, `sort`, `join`, `list`,
`unique`, `min`, `max`, `sum`, `batch`, `slice`, `map`, `select`, `reject`,
`selectattr`, `rejectattr`, `groupby`, `chain`, `zip`, `abs`, `int`, `float`,
`round`, `items`, `dictsort`, `attr`, `indent`, `pprint`, `tojson`, `urlencode`.

Tests: `defined`, `undefined`, `none`, `true`, `false`, `odd`, `even`,
`divisibleby`, comparisons (`eq`, `equalto`, `ne`, `lt`, `le`, `gt`, `ge`, and
their symbolic names), `in`, `string`, `number`, `integer`, `float`, `boolean`,
`sequence`, `mapping`, `iterable`, `startingwith`, `endingwith`, `containing`,
`safe`, `sameas`, `lower`, `upper`, `filter`, `test`.

## Inheritance, includes, and macros

```v
mut env := j2.new_environment()
env.add_template('base.html', '<title>{% block title %}j2{% endblock
%}</title>')!
child := env.template_from_string('{% extends "base.html" %}{% block title %}{{
page }} — {{ super() }}{% endblock %}')!
println(child.render_map({
	'page': j2.Value.from_string('Docs')
})!)
```

Output: `<title>Docs — j2</title>`

`{% include "partial.html" %}` inserts another template. `{% import "lib.html"
as lib %}` and `{% from "lib.html" import greet %}` expose macros from another
template.

```jinja
{% macro greet(name="Ada") %}
Hello {{ name }}
{% endmacro %}
{{ greet(name="Grace") }}
```

After `eval_to_state`, a macro can be called or a single block rendered:

```v
mut state := template.eval_to_state(j2.Value.from_none())!
text := state.call_macro('greet', []j2.Value{})!
block := state.render_block('title')!
```

## Custom filters, tests, and functions

```v
env.add_filter('shout', fn (mut _ j2.State, val j2.Value, _ []j2.Value,
_ map[string]j2.Value) !j2.Value {
	return j2.Value.from_string(val.str().to_upper())
})

env.add_test('short', fn (mut _ j2.State, val j2.Value, _ []j2.Value) !bool {
	return val.str().len < 4
})

env.add_function('repeat', fn (mut _ j2.State, args []j2.Value,
_ map[string]j2.Value) !j2.Value {
	text := args[0].str()
	count := args[1].as_int() or { return error('repeat expects an
integer') }
	return j2.Value.from_string(text.repeat(int(count)))
})

env.add_global('app', j2.Value.from_string('j2'))
```

```jinja
{{ "ada"|shout }}
{{ "ada" is short }}
{{ repeat("ha", 2) }}
{{ app }}
```

For a domain object, embed `j2.ObjectBase` and override the methods you
need. `get_attr` handles `{{ user.name }}`.

```v
struct User {
	j2.ObjectBase
	name string
}

fn (u &User) get_attr(name string) j2.Value {
	if name == 'name' {
		return j2.Value.from_string(u.name)
	}
	return j2.Value.undefined()
}
```

```v
user := &User{
	name: 'Ada'
}
template.render_map({
	'user': j2.Value.from_object(user)
})!
```

Assign the object to a variable first, as above: V 0.5.3 fails to compile
`j2.Value.from_object(&User{...})` with an inline literal.

## Loading templates

`path_loader` reads files inside a directory and rejects paths containing `..`:

```v
env.set_loader(j2.path_loader('templates'))
page := env.get_template('page.html')!
```

A custom loader returns source text by name. A successfully loaded template is
cached.

```v
env.set_loader(fn (name string) !string {
	return match name {
		'base.html' { '{% block body %}{% endblock %}' }
		else { error('template not found: ${name}') }
	}
})
```

Relative `include`, `extends`, and `import` paths can be rewritten with
`set_path_join_callback(fn (name string, parent string) string)`.

## Auto-escaping

By default, HTML escaping is enabled for `.html`, `.htm`, and `.xml`, and JSON
escaping for `.json`, `.json5`, `.js`, `.yaml`, and `.yml`. The suffixes `.j2`,
`.jinja`, and `.jinja2` are ignored when choosing the mode.

```v
page := env.template_from_named_string('page.html', '{{ name }}')!
println(page.render_map({
	'name': j2.Value.from_string('<Ada>')
})!)
```

Output: `&lt;Ada&gt;`

The `safe` filter marks a fragment that has already been prepared. The mode can
be overridden inside a template with `{% autoescape %}` or from the outside
with `set_auto_escape_func`.

## Undefined values

The behavior is set with `set_undefined_behavior`:

- `.lenient` prints the value as an empty string and treats it as false in
conditions;
- `.chainable` keeps attribute access on an undefined value undefined as well;
- `.semi_strict` fails on printing and iteration, while condition checks are
allowed;
- `.strict` fails when an undefined value is used.

```v
env.set_undefined_behavior(.strict)
```

## Syntax and whitespace

The markers can be replaced when the standard `{% %}`, `{{ }}`, and `{# #}`
conflict with the file format:

```v
env.set_syntax(j2.SyntaxConfig{
	block_start: '{%'
	block_end: '%}'
	var_start: '{{'
	var_end: '}}'
	comment_start: '{#'
	comment_end: '#}'
	line_statement_prefix: '#'
	line_comment_prefix: '##'
})
```

`set_whitespace` controls the trailing newline, removal of the first blank line
after a block (`trim_blocks`), and whitespace before a block (`lstrip_blocks`).
The `-` and `+` modifiers do the same inside a template.

## Errors and limits

Parse and render errors are `j2.J2Error` values and implement `IError`.
The error kind is available through `j2.kind_of`: syntax, a missing variable,
an unknown filter or function, division by zero, a missing template, exceeding
the recursion limit, and running out of fuel.

```v
page := env.template_from_string('{{ "a" + 1 }}') or {
	if j2.kind_of(err) or { j2.ErrorKind.invalid_operation } ==
.syntax {
		println(err.msg())
	}
	return
}
result := page.render(j2.Value.from_none()) or {
	println(err.msg())
	return
}
```

`set_debug(true)` stores the template name, source, and referenced locals in
the error. `set_fuel(u64(1000))` limits the number of evaluation steps.
`set_recursion_limit` limits the depth of `include` and recursion; the upper
bound is 500.

## Testing

```sh
v run tests/make_testdata.vsh
v test .
```

This runs all tests, including the shared Minijinja corpus: lexer, parser and
render tests. Failed render cases compare the error class, and successful cases
compare the result text. If a corpus suite fails, the status of each of its
cases is written to `tests/.corpus-manifests/`.

`v run tests/make_testdata.vsh --check` only compares the data and exits with
code 1 if it differs from the pinned revision.
