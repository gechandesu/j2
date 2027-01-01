module main

import j2

fn test_basic_render() {
	mut env := j2.new_environment()
	template := env.template_from_string('Hello {{ name }}!')!
	assert template.render_map({
		'name': j2.Value.from_string('Ada')
	})! == 'Hello Ada!'
}

fn test_control_flow_and_filters() {
	mut env := j2.new_environment()
	template := env.template_from_string('{% for item in items if item > 1 %}{{ item }}{% if not loop.last %},{% endif %}{% endfor %}|{{ "ada"|upper }}')!
	assert template.render_map({
		'items': j2.Value.from_seq([j2.Value.from_int(1), j2.Value.from_int(2), j2.Value.from_int(3)])
	})! == '2,3|ADA'
}

fn test_template_management_apis() {
	mut env := j2.new_environment()
	env.add_template('a.txt', 'A')!
	env.add_template('b.txt', 'B')!
	assert env.templates().len == 2
	env.remove_template('a.txt')
	if _ := env.get_template('a.txt') {
		assert false, 'removed template is still available'
	}
	env.clear_templates()
	assert env.templates().len == 0
}

fn test_path_join_callback() {
	mut env := j2.new_environment()
	env.add_template('partials/header.html', 'Header')!
	env.set_path_join_callback(fn (name string, parent string) string {
		mut parts := parent.split('/')
		if parts.len > 0 {
			parts.delete_last()
		}
		for segment in name.split('/') {
			if segment == '.' {
				continue
			} else if segment == '..' {
				if parts.len > 0 {
					parts.delete_last()
				}
			} else {
				parts << segment
			}
		}
		return parts.join('/')
	})
	template := env.template_from_named_string('pages/home.html', '{% include "../partials/header.html" %}')!
	assert template.render(j2.Value.from_none())! == 'Header'
}

fn test_autoescape_defaults_and_json() {
	mut env := j2.new_environment()
	html_template := env.template_from_named_string('page.html', '{{ value }}')!
	assert html_template.render_map({
		'value': j2.Value.from_string('<Ada>')
	})!.contains('&lt;Ada&gt;')
	json_template := env.template_from_named_string('data.json', '{{ value }}')!
	assert json_template.render_map({
		'value': j2.Value.from_string('hello')
	})! == '"hello"'
}

fn test_fuel_and_recursion_limits() {
	mut env := j2.new_environment()
	env.set_fuel(u64(1))
	template := env.template_from_string('{{ 42 }}')!
	if result := template.render(j2.Value.from_none()) {
		assert false, 'expected out of fuel, got ${result}'
	} else {
		assert j2.kind_of(err) or { j2.ErrorKind.syntax } == .out_of_fuel
	}

	mut recursive := j2.new_environment()
	recursive.set_recursion_limit(1)
	recursive.add_template('self.html', '{% include "self.html" %}')!
	self_template := recursive.get_template('self.html')!
	if result := self_template.render(j2.Value.from_none()) {
		assert false, 'expected recursion failure, got ${result}'
	} else {
		assert j2.kind_of(err) or { j2.ErrorKind.syntax } == .bad_include
	}
}

fn test_undefined_behavior_modes() {
	mut lenient := j2.new_environment()
	lenient.set_undefined_behavior(.lenient)
	assert render_source(mut lenient, '<{{ missing }}>')! == '<>'
	assert render_source(mut lenient, '{{ not missing }}')! == 'True'

	mut strict := j2.new_environment()
	strict.set_undefined_behavior(.strict)
	if result := render_source(mut strict, '{{ missing }}') {
		assert false, 'expected strict undefined error, got ${result}'
	} else {
		assert j2.kind_of(err) or { j2.ErrorKind.syntax } == .undefined_var
	}

	mut chainable := j2.new_environment()
	chainable.set_undefined_behavior(.chainable)
	assert render_source(mut chainable, '<{{ missing.attr }}>')! == '<>'
}

fn test_macros_inheritance_and_custom_filter() {
	mut env := j2.new_environment()
	env.add_filter('shout', fn (mut state j2.State, val j2.Value, args []j2.Value, kwargs map[string]j2.Value) !j2.Value {
		return j2.Value.from_string(val.str().to_upper())
	})
	env.add_template('base.html', '{% block title %}Base{% endblock %}')!
	template := env.template_from_string('{% extends "base.html" %}{% block title %}{{ "ada"|shout }}{% endblock %}')!
	assert template.render(j2.Value.from_none())! == 'ADA'
	macro_template := env.template_from_string('{% macro greet(name="Ada") %}Hello {{ name }}{% endmacro %}{{ greet() }}')!
	assert macro_template.render(j2.Value.from_none())! == 'Hello Ada'
}

fn test_value_operations() {
	assert j2.Value.from_int(7).div(j2.Value.from_int(2))!.as_float() or { -1 } == 3.5
	assert j2.Value.from_int(-7).floor_div(j2.Value.from_int(2))!.as_int() or { 0 } == -4
	if _ := j2.Value.from_int(1).div(j2.Value.from_int(0)) {
		assert false, 'expected division by zero'
	}
	assert j2.Value.from_string('ab').mul(j2.Value.from_int(3))!.str() == 'ababab'
	assert j2.Value.from_seq([j2.Value.from_int(2), j2.Value.from_int(1)]).contains(j2.Value.from_int(1))
}

fn render_source(mut env j2.Environment, source string) !string {
	template := env.template_from_string(source)!
	return template.render(j2.Value.from_none())
}

fn test_value_truthiness_and_arithmetic() {
	assert !j2.Value.undefined().is_true()
	assert !j2.Value.from_none().is_true()
	assert j2.Value.from_bool(true).is_true()
	assert !j2.Value.from_int(0).is_true()
	assert j2.Value.from_string('').add(j2.Value.from_string('Ada'))!.str() == 'Ada'
	assert j2.Value.from_int(20).add(j2.Value.from_int(22))!.as_int() or { -1 } == 42
	assert j2.Value.from_int(7).div(j2.Value.from_int(2))!.as_float() or { -1 } == 3.5
}

fn test_sequence_and_map_lookup() {
	items := j2.Value.from_seq([j2.Value.from_string('a'), j2.Value.from_string('b')])
	assert items.get_item(j2.Value.from_int(1)).str() == 'b'
	context := j2.Value.from_map({
		'name': j2.Value.from_string('Ada')
	})
	assert context.get_attr('name').str() == 'Ada'
	assert context.get_attr('missing').is_undefined()
}
