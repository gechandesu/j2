module main

import j2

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

fn main() {
	println(render_hello()!)
	println(render_fields()!)
	println(render_page()!)
	println(render_extensions()!)
	println(render_user()!)
	println(render_escaped()!)
}

fn render_hello() !string {
	mut env := j2.new_environment()
	template := env.template_from_string('Hello {{ name }}!')!
	return template.render_map({
		'name': j2.Value.from_string('Ada')
	})
}

fn render_fields() !string {
	mut env := j2.new_environment()
	template := env.template_from_string('{{ user.name }} likes {{ items[0] }}.')!
	return template.render_map({
		'user':  j2.Value.from_map({
			'name': j2.Value.from_string('Ada')
		})
		'items': j2.Value.from_seq([
			j2.Value.from_string('lexer'),
			j2.Value.from_string('parser'),
		])
	})
}

fn render_page() !string {
	mut env := j2.new_environment()
	env.add_template('base.html', '<title>{% block title %}j2{% endblock %}</title>')!
	child := env.template_from_string('{% extends "base.html" %}{% block title %}{{ page }} — {{ super() }}{% endblock %}')!
	return child.render_map({
		'page': j2.Value.from_string('Docs')
	})
}

fn render_extensions() !string {
	mut env := j2.new_environment()
	env.add_filter('shout', fn (mut state j2.State, val j2.Value, args []j2.Value, kwargs map[string]j2.Value) !j2.Value {
		return j2.Value.from_string(val.str().to_upper())
	})
	env.add_test('short', fn (mut state j2.State, val j2.Value, args []j2.Value) !bool {
		return val.str().len < 4
	})
	env.add_function('repeat', fn (mut state j2.State, args []j2.Value, kwargs map[string]j2.Value) !j2.Value {
		text := args[0].str()
		count := args[1].as_int() or { return error('repeat expects an integer') }
		return j2.Value.from_string(text.repeat(int(count)))
	})
	env.add_global('app', j2.Value.from_string('j2'))
	template := env.template_from_string('{{ "ada"|shout }} {{ "ada" is short }} {{ repeat("ha", 2) }} {{ app }}')!
	return template.render(j2.Value.from_none())
}

fn render_user() !string {
	mut env := j2.new_environment()
	template := env.template_from_string('{{ user.name }}')!
	user := &User{
		name: 'Ada'
	}
	return template.render_map({
		'user': j2.Value.from_object(user)
	})
}

fn render_escaped() !string {
	mut env := j2.new_environment()
	page := env.template_from_named_string('page.html', '{{ name }}')!
	return page.render_map({
		'name': j2.Value.from_string('<Ada>')
	})
}
