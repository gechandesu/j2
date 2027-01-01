module j2

import os
import strings
import testutil

const corpus_root = os.join_path(@VMODROOT, 'tests', 'testdata')
const corpus_snapshot_root = os.join_path(corpus_root, 'snapshots')
const corpus_refs_root = os.join_path(corpus_root, 'inputs', 'refs')
const go_snapshot_root = os.join_path(corpus_root, 'go-snapshots')
const manifest_root = os.join_path(@VMODROOT, 'tests', '.corpus-manifests')

fn test_has_testdata() {
	assert os.exists(corpus_root), 'tests/testdata is not present, run `v run tests/make_testdata.vsh` first'
}

// go_tests.txt lists the Go tests of the pinned Minijinja revision as `path:TestName`.
fn test_go_test_inventory_has_v_analogues() {
	go_tests := os.read_lines(os.join_path(@VMODROOT, 'tests', 'testdata', 'go_tests.txt'))!
	assert go_tests.len > 0
	missing := go_tests.filter(!go_test_is_covered(it.all_after(':Test').to_lower()))
	assert missing.len == 0, 'missing V analogues: ${missing.join(', ')}'
}

fn go_test_is_covered(name string) bool {
	corpus := ['templates', 'lexer', 'parser']
	if name in corpus {
		return true
	}
	groups := [
		['version', 'basicrender', 'variabletypes', 'dottedintegerlookup', 'chainedcomparisons',
			'forloop', 'looplocalsdonotpersistbetweeniterations', 'forloopwithindex', 'forloopelse',
			'ifcondition', 'ifelse', 'ifelif', 'arithmetic', 'comparisons', 'logicaloperators',
			'divisionbyzeroerrors', 'repeatedsequencesizelimit', 'stringconcat', 'filters',
			'roundnonfinitewithnegativeprecision', 'defaultfilter', 'tests',
			'upperandlowerrejectnonstrings', 'undefinedisasequence', 'booleansarenumbers',
			'operatoraliastests', 'inoperator', 'attributeaccess', 'indexaccess', 'rangefunction',
			'setstatement', 'withblock', 'ternaryexpression', 'htmlescaping', 'safefilter', 'macro',
			'macrowithdefault', 'include', 'tuples', 'slicing', 'dictliteral', 'nestedforloop',
			'forloopfilter', 'templateextends', 'templateextendswithsuper',
			'templateextendsmultiplelevels', 'templateextendswithvariable',
			'requiredblockerrorswithoutoverride', 'requiredblockcanbeoverriddenacrossinheritance',
			'intermediaterequiredblockcountsasoverride', 'requiredblockvalidation', 'import',
			'fromimport', 'fromimportwithalias', 'looprecursion', 'tojsonfilter', 'urlencodefilter',
			'callableobject', 'joinercallable', 'namespace', 'renderctx', 'stateaccessors',
			'oneshotiterator', 'oneshotiteratorpartialconsumption', 'oneshotiteratorconsumed',
			'oneshotiteratorstring', 'titlefilterwordboundaries'],
		['formatfilter', 'formatfilterlargeprecision', 'operatoraliases', 'templatemanagementapis',
			'pathjoincallback', 'autoescapedefaults', 'autoescapejsonrendering',
			'autoescapecustomformatter', 'autoescapejsonblock', 'fueltracking', 'outoffuel',
			'recursionlimit', 'debugmode'],
		['stringfilterspreservesafety', 'bytestringfiltersemantics',
			'composingfiltersescapeunsafefragments', 'safeformatescapeswithoutautoescape',
			'filtersafetyusescustomformatter', 'indentpreservessafefilterblocks'],
		['lenientundefinedbehavior', 'semistrictundefinedbehavior', 'strictundefinedbehavior',
			'chainableundefinedbehavior'],
		['evaltostate', 'evaltostateinheritance', 'rendertowrite', 'setformatter', 'callmacrokw'],
		['unknownmethodcallback', 'unknownmethodresolutionorder', 'unknownmethodargumentsevaluatedonce',
			'unknownmethodcallbackcanhandleundefined', 'unknownmethodcallbackerrors',
			'unknownmethodpythoncompatibility'],
		['loopchangedwithpulliterator'],
		['minmaxcustomcomparison'],
		['valuebyindex', 'safestring', 'undefined', 'floattostring', 'valueequality', 'floatequality',
			'valuecomparison', 'sequencecomparison', 'valuesort', 'sortdifferenttypes',
			'mapobjectiteration', 'seqobjectiteration', 'customobjectcompare', 'valuetruthiness',
			'valueiterdistinguishesemptyfromnoniterable', 'valuekind', 'objectkind', 'valuecontains',
			'valueclone', 'valuerepr', 'makeiterablemultipleiterations', 'oneshotiteratorbasic',
			'negativeindex', 'stringindex', 'valuelen', 'valuesameas'],
		['objectrepr', 'seqobject', 'mapobject', 'callableobject', 'methodcallable', 'objectwithcmp',
			'reversibleobject', 'reverseiterateseqobject', 'reverseiteratemapobject', 'makeiterable',
			'makeiterablefromslice', 'oneshotiterator_fullconsumption',
			'oneshotiterator_partialconsumption', 'oneshotiterator_string', 'makeobjectmap',
			'objectwithlen', 'objectwithtruth', 'objecttruthfromlength', 'objectwithstring',
			'getobjectreprdefault', 'iterateobjectnoniterable', 'reverseiterateobjectnonreversible'],
		['stringrepeatsizelimit', 'emptystringlargerepeat', 'floorintegerdivision',
			'floorintegerdivisionoverflow', 'floatdivisionandremainder', 'divisionbyzero'],
		['fromanypreservesfloattypes', 'fromanyconvertsjsonnumberbyliteral',
			'fromanyconvertsjsonnumbersincontainers'],
		['parsetestinputrejectsoutofrangejsonnumber'],
		['lexerbasic', 'lexerstringescapecompatibility', 'lexerunexpectedcharacterreportsrune'],
		['parserbasic'],
		['limitedrepr', 'renderdebuginfo'],
	]
	for group in groups {
		if name in group {
			return true
		}
	}
	return false
}

fn test_lexer_corpus() {
	inputs := testutil.corpus_inputs(os.join_path(corpus_root, 'lexer-inputs')) or {
		assert false, 'cannot read lexer corpus: ${err}'
		return
	}
	assert inputs.len > 0
	mut results := []testutil.CorpusResult{}
	for input_path in inputs {
		case_name := os.file_name(input_path)
		snapshot_path := testutil.snapshot_path(corpus_snapshot_root, 'test_lexer__lexer',
			input_path)
		actual := render_lexer_case(input_path) or { 'error: ${err}' }
		results << compare_case('lexer', case_name, snapshot_path, actual, false)
	}
	finish_suite('lexer', results)
}

fn test_parser_corpus() {
	inputs := testutil.corpus_inputs(os.join_path(corpus_root, 'parser-inputs')) or {
		assert false, 'cannot read parser corpus: ${err}'
		return
	}
	assert inputs.len > 0
	mut results := []testutil.CorpusResult{}
	for input_path in inputs {
		case_name := os.file_name(input_path)
		snapshot_path := testutil.snapshot_path(corpus_snapshot_root, 'test_parser__parser',
			input_path)
		source := os.read_file(input_path) or { '' }
		actual := format_result(parse_default(source, case_name))
		results << compare_case('parser', case_name, snapshot_path, actual, false)
	}
	finish_suite('parser', results)
}

fn test_vm_corpus() {
	inputs := testutil.corpus_inputs(os.join_path(corpus_root, 'inputs')) or {
		assert false, 'cannot read vm corpus: ${err}'
		return
	}
	assert inputs.len > 0
	refs := load_ref_templates()
	mut results := []testutil.CorpusResult{}
	for input_path in inputs {
		case_name := os.file_name(input_path)
		go_snapshot := os.join_path(go_snapshot_root, '${case_name}.snap')
		snapshot_path := if os.exists(go_snapshot) {
			go_snapshot
		} else {
			testutil.snapshot_path(corpus_snapshot_root, 'test_templates__vm', input_path)
		}
		actual := render_vm_case(input_path, case_name, refs)
		results << compare_case('vm', case_name, snapshot_path, actual, true)
	}
	finish_suite('vm', results)
}

fn render_lexer_case(input_path string) !string {
	input := testutil.parse_test_input_file(input_path)!
	syntax_cfg, ws_cfg := corpus_configs(input.settings)
	tokens := tokenize(input.template, syntax_cfg, ws_cfg)!
	mut sb := strings.new_builder(256)
	for tok in tokens {
		sb.write_string(tok.format_for_snapshot(input.template))
		sb.write_string('\n')
	}
	return sb.str()
}

fn corpus_configs(settings testutil.TestSettings) (SyntaxConfig, WhitespaceConfig) {
	mut syntax_cfg := default_syntax()
	if settings.markers.len == 6 && settings.markers.any(it != '') {
		syntax_cfg.block_start = settings.markers[0]
		syntax_cfg.block_end = settings.markers[1]
		syntax_cfg.var_start = settings.markers[2]
		syntax_cfg.var_end = settings.markers[3]
		syntax_cfg.comment_start = settings.markers[4]
		syntax_cfg.comment_end = settings.markers[5]
	}
	syntax_cfg.line_statement_prefix = settings.line_statement_prefix
	syntax_cfg.line_comment_prefix = settings.line_comment_prefix
	ws_cfg := WhitespaceConfig{
		keep_trailing_newline: settings.keep_trailing_newline
		lstrip_blocks:         settings.lstrip_blocks
		trim_blocks:           settings.trim_blocks
	}
	return syntax_cfg, ws_cfg
}

fn load_ref_templates() map[string]string {
	mut refs := map[string]string{}
	entries := os.ls(corpus_refs_root) or { return refs }
	for name in entries {
		path := os.join_path(corpus_refs_root, name)
		if os.is_file(path) {
			refs[name] = os.read_file(path) or { continue }
		}
	}
	return refs
}

fn corpus_get_args(mut _ State, args []Value, kwargs map[string]Value) !Value {
	mut result := args.clone()
	if kwargs.len > 0 {
		result << Value.from_map(kwargs)
	}
	return Value.from_seq(result)
}

fn render_vm_case(input_path string, case_name string, refs map[string]string) string {
	content := os.read_file(input_path) or { return 'cannot read input: ${err}' }
	input := testutil.parse_test_input(content) or { return 'cannot parse input: ${err}' }
	parts := content.split_nth('\n---\n', 2)
	mut ctx := map[string]Value{}
	if parts.len > 0 && parts[0].trim_space().len > 0 {
		parsed := Value.from_json(parts[0]) or { return 'invalid JSON context: ${err}' }
		ctx = (parsed.as_map() or { map[string]Value{} }).clone()
		ctx.delete('\$settings')
	}
	ctx['one_shot_iterator'] = Value.make_one_shot_iterator([Value.from_int(0), Value.from_int(1),
		Value.from_int(2)])

	mut env := new_environment()
	syntax_cfg, ws_cfg := corpus_configs(input.settings)
	env.set_syntax(syntax_cfg)
	env.set_whitespace(ws_cfg)
	match input.settings.undefined {
		'strict' { env.set_undefined_behavior(.strict) }
		'semi-strict', 'semi_strict' { env.set_undefined_behavior(.semi_strict) }
		'chainable' { env.set_undefined_behavior(.chainable) }
		else {}
	}
	for name, source in refs {
		env.add_template(name, source) or { return 'cannot add ref template ${name}: ${err}' }
	}
	env.add_function('get_args', corpus_get_args)
	env.add_template(case_name, input.template) or {
		return '!!!SYNTAX ERROR!!!\n\n${err}\n\n${err.msg()}\n'
	}
	tmpl := env.get_template(case_name) or { return '!!!ERROR!!!\n\n${err}\n\n${err.msg()}\n' }
	result := tmpl.render(Value.from_map(ctx)) or {
		return '!!!ERROR!!!\n\n${err}\n\n${err.msg()}\n'
	}
	return result + '\n'
}

fn compare_case(suite string, case_name string, snapshot_path string, actual string, fuzzy_errors bool) testutil.CorpusResult {
	snapshot := testutil.parse_snapshot_file(snapshot_path) or {
		return testutil.CorpusResult{
			suite:  suite
			case_:  case_name
			passed: false
			detail: 'snapshot not found: ${snapshot_path}'
		}
	}
	expected := snapshot.expected
	is_error := expected.starts_with('!!!ERROR!!!') || expected.starts_with('!!!SYNTAX ERROR!!!')
	passed := if fuzzy_errors && is_error {
		testutil.compare_error_output(expected, actual)
	} else {
		testutil.compare_output(expected, actual)
	}
	return testutil.CorpusResult{
		suite:  suite
		case_:  case_name
		passed: passed
		detail: if passed {
			''
		} else {
			testutil.diff(testutil.normalize_output(expected), testutil.normalize_output(actual))
		}
	}
}

// finish_suite fails the test if any case failed. The manifest with the status
// of every case is kept only for failed suites.
fn finish_suite(suite string, results []testutil.CorpusResult) {
	manifest := os.join_path(manifest_root, '${suite}.txt')
	failures := results.filter(!it.passed)
	if failures.len > 0 {
		os.mkdir_all(manifest_root) or { assert false, err.msg() }
		testutil.write_manifest(manifest, results) or { assert false, err.msg() }
	} else if os.exists(manifest) {
		os.rm(manifest) or { assert false, err.msg() }
		if os.is_dir_empty(manifest_root) {
			os.rmdir(manifest_root) or { assert false, err.msg() }
		}
	}
	mut report := []string{}
	for f in failures {
		report << '${f.case_}:\n${f.detail}'
	}
	assert failures.len == 0, '${failures.len}/${results.len} ${suite} cases failed:\n${report.join('\n')}'
}
