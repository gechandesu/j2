module main

import j2

const raw_html = '<h1>Lorem ipsum</h1>
<p>Lorem ipsum dolor sit amet, <strong>consectetur adipiscing</strong> elit.</p>
<p>Sed do eiusmod tempor incididunt ut <em>labore et dolore</em> magna aliqua.</p>'

const page_source = '<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{{ title }}</title>
</head>
<body>
{{ content|safe }}
</body>
</html>'

fn main() {
	mut env := j2.new_environment()
	// The .html extension in the template name enables HTML auto-escaping.
	template := env.template_from_named_string('page.html', page_source)!
	// The title is escaped, while the `safe` filter inserts the content as is.
	// Use `safe` only with trusted HTML.
	println(template.render_map({
		'title':   j2.Value.from_string('Lorem & ipsum')
		'content': j2.Value.from_string(raw_html)
	})!)
}
