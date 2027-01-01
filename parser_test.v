module j2

import os
import testutil

const testdata_dir = os.join_path(@VMODROOT, 'tests', 'testdata')
const parser_input_dir = os.join_path(testdata_dir, 'parser-inputs')
const snapshot_dir = os.join_path(testdata_dir, 'snapshots')

fn parse_default(source string, filename string) Result {
	template := parse(source, filename, default_syntax(), default_whitespace()) or {
		if err is ParseError { return Result{ err: err } }
		return Result{ err: ParseError{ kind: 'ParseError', detail: err.msg(), name: filename } }
	}
	return Result{ template: template }
}

fn format_result(result Result) string {
	if err := result.err {
		return 'Err(\n    Error {\n        kind: ${err.kind},\n        detail: ${parser_quote(err.detail)},\n        name: ${parser_quote(err.name)},\n        line: ${err.line},\n    },\n)'
	}
	template := result.template or { return '' }
	return 'Ok(\n    ${debug_string(template, 1)},\n)'
}

fn test_parser() {
	inputs := testutil.corpus_inputs(parser_input_dir) or {
		assert false, err.msg()
		return
	}
	assert inputs.len > 0, 'no parser inputs found'
	mut failures := []string{}
	for input_path in inputs {
		input_name := os.file_name(input_path)
		template := os.read_file(input_path) or {
			failures << '${input_name}: ${err}'
			continue
		}
		actual := format_result(parse_default(template, input_name))
		snapshot_path := testutil.snapshot_path(snapshot_dir, 'test_parser__parser', input_path)
		snapshot := testutil.parse_snapshot_file(snapshot_path) or {
			failures << '${input_name}: snapshot not found: ${snapshot_path}'
			continue
		}
		expected := testutil.normalize_output(snapshot.expected)
		if !testutil.compare_output(expected, actual) {
			failures << '${input_name}: output mismatch\n${testutil.diff(expected, testutil.normalize_output(actual))}'
		}
	}
	assert failures.len == 0, failures.join('\n')
}

fn test_parser_basic() {
	result := parse_default('Hello {{ name }}!', 'test.html')
	assert result.err == none
	template := result.template or {
		assert false
		return
	}
	assert template.children.len == 3
	raw := template.children[0] as EmitRaw
	assert raw.raw == 'Hello '
	emit := template.children[1] as EmitExpr
	name := emit.expr as Var
	assert name.id == 'name'
	last := template.children[2] as EmitRaw
	assert last.raw == '!'
}
