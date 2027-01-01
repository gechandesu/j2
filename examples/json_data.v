module main

import j2

const json_data = '{
    "site": {"title": "example.com", "labels": {"domain": "example.com", "use_tls": true, "web_cache_ttl": 3600}},
    "copyright": "copyright holder"
}'

// The macro calls itself for nested objects and arrays, so the template does
// not depend on the structure of the JSON document.
const template_source = '
{%- macro show(value, depth=0) -%}
{%- if value is mapping and value -%}
{%- for key, item in value|items %}
{{ "  " * depth }}{{ key }}:{{ show(item, depth + 1) }}
{%- endfor -%}
{%- elif value is sequence and value -%}
{%- for item in value %}
{{ "  " * depth }}-{{ show(item, depth + 1) }}
{%- endfor -%}
{%- else %} {{ value }}
{%- endif -%}
{%- endmacro -%}
{{ show(data)|trim }}'

fn main() {
	data := j2.Value.from_json(json_data)!
	mut env := j2.new_environment()
	template := env.template_from_string(template_source)!
	println(template.render_map({
		'data': data
	})!)
}
