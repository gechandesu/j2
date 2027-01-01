module testutil

import os

pub struct TestSettings {
pub mut:
	keep_trailing_newline bool
	lstrip_blocks         bool
	trim_blocks           bool
	markers               []string
	line_statement_prefix string
	line_comment_prefix   string
	undefined             string
}

pub struct TestInput {
pub mut:
	context  map[string]string
	template string
	settings TestSettings
}

pub struct Snapshot {
pub:
	expected string
	meta     map[string]string
}

pub struct CorpusResult {
pub:
	suite  string
	case_  string
	passed bool
	detail string
}

pub fn parse_test_input(content string) !TestInput {
	parts := content.split_nth('\n---\n', 2)
	json_source := if parts.len > 0 { parts[0] } else { '' }
	template := if parts.len > 1 { parts[1] } else { '' }
	mut input := TestInput{
		context:  map[string]string{}
		template: template
	}
	if json_source.trim_space().len == 0 {
		return input
	}
	input.context = parse_flat_json(json_source)!
	if settings_source := input.context['\$settings'] {
		input.settings = parse_settings(settings_source)!
		input.context.delete('\$settings')
	} else {
		input.settings = parse_settings(json_source) or { TestSettings{} }
	}
	return input
}

pub fn parse_test_input_file(path string) !TestInput {
	return parse_test_input(os.read_file(path)!)
}

fn parse_snapshot(content string) Snapshot {
	without_opening := content.trim_string_left('---\n')
	parts := without_opening.split_nth('\n---\n', 2)
	if parts.len == 1 {
		return Snapshot{
			expected: content
			meta:     map[string]string{}
		}
	}
	mut meta := map[string]string{}
	for line in parts[0].split_into_lines() {
		if !line.starts_with(' ') && line.contains(':') {
			key, value := line.split_once(':') or { continue }
			meta[key] = value.trim_space().trim('"')
		}
	}
	return Snapshot{
		expected: parts[1]
		meta:     meta
	}
}

pub fn parse_snapshot_file(path string) !Snapshot {
	return parse_snapshot(os.read_file(path)!)
}

pub fn snapshot_path(directory string, prefix string, input_path string) string {
	return os.join_path(directory, '${prefix}@${os.file_name(input_path)}.snap')
}

pub fn normalize_output(output string) string {
	return output.trim_right('\n') + '\n'
}

pub fn compare_output(expected string, actual string) bool {
	return normalize_output(expected) == normalize_output(actual)
}

pub fn compare_error_output(expected string, actual string) bool {
	expected_trimmed := expected.trim_space()
	actual_trimmed := actual.trim_space()
	expected_syntax := expected_trimmed.starts_with('!!!SYNTAX ERROR!!!')
	actual_syntax := actual_trimmed.starts_with('!!!SYNTAX ERROR!!!')
	expected_runtime := expected_trimmed.starts_with('!!!ERROR!!!')
	actual_runtime := actual_trimmed.starts_with('!!!ERROR!!!')
	return expected_syntax == actual_syntax && expected_runtime == actual_runtime
		&& (expected_syntax || expected_runtime)
}

pub fn diff(expected string, actual string) string {
	if expected == actual {
		return ''
	}
	return '=== Expected ===\n${expected}\n=== Actual ===\n${actual}\n=== End ===\n'
}

pub fn corpus_inputs(directory string) ![]string {
	mut inputs := []string{}
	for path in os.ls(directory)! {
		if path.ends_with('.txt') || path.ends_with('.html') {
			inputs << os.join_path(directory, path)
		}
	}
	inputs.sort()
	return inputs
}

pub fn write_manifest(path string, results []CorpusResult) ! {
	mut lines := []string{}
	for result in results {
		status := if result.passed { 'pass' } else { 'fail' }
		lines << '${result.suite}\t${result.case_}\t${status}'
	}
	os.write_file(path, lines.join('\n') + '\n')!
}

fn parse_settings(source string) !TestSettings {
	values := parse_flat_json(source)!
	return TestSettings{
		keep_trailing_newline: values['keep_trailing_newline'] == 'true'
		lstrip_blocks:         values['lstrip_blocks'] == 'true'
		trim_blocks:           values['trim_blocks'] == 'true'
		markers:               parse_string_array(values['markers'])
		line_statement_prefix: values['line_statement_prefix']
		line_comment_prefix:   values['line_comment_prefix']
		undefined:             values['undefined']
	}
}

fn parse_string_array(source string) []string {
	if !source.starts_with('[') || !source.ends_with(']') {
		return []string{}
	}
	mut result := []string{}
	for item in source[1..source.len - 1].split(',') {
		result << item.trim_space().trim('"')
	}
	return result
}

// parse_flat_json supports the shallow objects and arrays used by the corpus.
fn parse_flat_json(source string) !map[string]string {
	mut result := map[string]string{}
	text := source.trim_space()
	if !text.starts_with('{') || !text.ends_with('}') {
		return error('test JSON must be an object')
	}
	mut index := 1
	for index < text.len - 1 {
		for index < text.len && text[index] in [` `, `\n`, `\r`, `\t`, `,`] {
			index++
		}
		if index >= text.len - 1 {
			break
		}
		key, next_index := read_json_string(text, index)!
		index = skip_json_space(text, next_index)
		if index >= text.len || text[index] != `:` {
			return error('missing JSON separator')
		}
		index = skip_json_space(text, index + 1)
		value, value_end := read_json_value(text, index)!
		result[key] = value
		index = value_end
	}
	return result
}

fn read_json_string(source string, start int) !(string, int) {
	if start >= source.len || source[start] != `"` {
		return error('expected JSON string')
	}
	mut index := start + 1
	mut value := ''
	for index < source.len {
		ch := source[index]
		if ch == `\\` && index + 1 < source.len {
			value += source[index..index + 2]
			index += 2
			continue
		}
		if ch == `"` {
			return value, index + 1
		}
		value += ch.ascii_str()
		index++
	}
	return error('unterminated JSON string')
}

fn read_json_value(source string, start int) !(string, int) {
	if start >= source.len {
		return error('missing JSON value')
	}
	if source[start] == `"` {
		value, end := read_json_string(source, start)!
		return value, end
	}
	end_char := if source[start] == `{` {
		`}`
	} else if source[start] == `[` {
		`]`
	} else {
		` `
	}
	if end_char != ` ` {
		mut depth := 0
		for index in start .. source.len {
			if source[index] == source[start] {
				depth++
			} else if source[index] == end_char {
				depth--
				if depth == 0 {
					return source[start..index + 1], index + 1
				}
			}
		}
		return error('unterminated JSON value')
	}
	mut index := start
	for index < source.len && source[index] !in [`,`, `}`, `\n`, `\r`] {
		index++
	}
	return source[start..index].trim_space(), index
}

fn skip_json_space(source string, start int) int {
	mut index := start
	for index < source.len && source[index] in [` `, `\n`, `\r`, `\t`] {
		index++
	}
	return index
}
