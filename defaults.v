module j2

fn register_default_filters(mut env Environment) {
	env.add_filter('upper', filter_upper)
	env.add_filter('lower', filter_lower)
	env.add_filter('capitalize', filter_capitalize)
	env.add_filter('title', filter_title)
	env.add_filter('trim', filter_trim)
	env.add_filter('replace', filter_replace)
	env.add_filter('format', filter_format)
	env.add_filter('default', filter_default)
	env.add_filter('d', filter_default)
	env.add_filter('safe', filter_safe)
	env.add_filter('escape', filter_escape)
	env.add_filter('e', filter_escape)
	env.add_filter('string', filter_string)
	env.add_filter('bool', filter_bool)
	env.add_filter('split', filter_split)
	env.add_filter('lines', filter_lines)
	env.add_filter('length', filter_length)
	env.add_filter('count', filter_length)
	env.add_filter('first', filter_first)
	env.add_filter('last', filter_last)
	env.add_filter('reverse', filter_reverse)
	env.add_filter('sort', filter_sort)
	env.add_filter('join', filter_join)
	env.add_filter('list', filter_list)
	env.add_filter('unique', filter_unique)
	env.add_filter('min', filter_min)
	env.add_filter('max', filter_max)
	env.add_filter('sum', filter_sum)
	env.add_filter('batch', filter_batch)
	env.add_filter('slice', filter_slice)
	env.add_filter('map', filter_map)
	env.add_filter('select', filter_select)
	env.add_filter('reject', filter_reject)
	env.add_filter('selectattr', filter_selectattr)
	env.add_filter('rejectattr', filter_rejectattr)
	env.add_filter('groupby', filter_groupby)
	env.add_filter('chain', filter_chain)
	env.add_filter('zip', filter_zip)
	env.add_filter('abs', filter_abs)
	env.add_filter('int', filter_int)
	env.add_filter('float', filter_float)
	env.add_filter('round', filter_round)
	env.add_filter('items', filter_items)
	env.add_filter('dictsort', filter_dictsort)
	env.add_filter('attr', filter_attr)
	env.add_filter('indent', filter_indent)
	env.add_filter('pprint', filter_pprint)
	env.add_filter('tojson', filter_tojson)
	env.add_filter('urlencode', filter_urlencode)
}

fn register_default_tests(mut env Environment) {
	env.add_test('defined', test_defined)
	env.add_test('undefined', test_undefined)
	env.add_test('none', test_none)
	env.add_test('true', test_true)
	env.add_test('false', test_false)
	env.add_test('odd', test_odd)
	env.add_test('even', test_even)
	env.add_test('divisibleby', test_divisibleby)
	env.add_test('eq', test_eq)
	env.add_test('equalto', test_eq)
	env.add_test('==', test_eq)
	env.add_test('ne', test_ne)
	env.add_test('!=', test_ne)
	env.add_test('lt', test_lt)
	env.add_test('lessthan', test_lt)
	env.add_test('<', test_lt)
	env.add_test('le', test_le)
	env.add_test('<=', test_le)
	env.add_test('gt', test_gt)
	env.add_test('greaterthan', test_gt)
	env.add_test('>', test_gt)
	env.add_test('ge', test_ge)
	env.add_test('>=', test_ge)
	env.add_test('in', test_in)
	env.add_test('string', test_string)
	env.add_test('number', test_number)
	env.add_test('integer', test_integer)
	env.add_test('int', test_integer)
	env.add_test('float', test_float)
	env.add_test('boolean', test_boolean)
	env.add_test('sequence', test_sequence)
	env.add_test('mapping', test_mapping)
	env.add_test('iterable', test_iterable)
	env.add_test('startingwith', test_startingwith)
	env.add_test('endingwith', test_endingwith)
	env.add_test('containing', test_containing)
	env.add_test('safe', test_safe)
	env.add_test('escaped', test_safe)
	env.add_test('sameas', test_sameas)
	env.add_test('lower', test_lower)
	env.add_test('upper', test_upper)
	env.add_test('filter', test_filter)
	env.add_test('test', test_test)
}

fn register_default_functions(mut env Environment) {
	env.add_function('range', fn_range)
	env.add_function('dict', fn_dict)
	env.add_function('cycler', fn_cycler)
	env.add_function('joiner', fn_joiner)
	env.add_function('namespace', fn_namespace)
	env.add_function('debug', fn_debug)
	env.add_function('lipsum', fn_lipsum)
}

fn fn_range(mut _ State, args []Value, _ map[string]Value) !Value {
	mut start := i64(0)
	mut stop := i64(0)
	mut step := i64(1)
	match args.len {
		1 {
			stop = args[0].as_int() or { 0 }
		}
		2 {
			start = args[0].as_int() or { 0 }
			stop = args[1].as_int() or { 0 }
		}
		3 {
			start = args[0].as_int() or { 0 }
			stop = args[1].as_int() or { 0 }
			step = args[2].as_int() or { 0 }
		}
		else {
			return Value.from_iterator('range', []Value{})
		}
	}
	if step == 0 {
		return error('range step cannot be zero')
	}
	mut length := i64(0)
	if step > 0 {
		if stop > start {
			length = (stop - start + step - 1) / step
		}
	} else if stop < start {
		neg_step := -step
		length = (start - stop + neg_step - 1) / neg_step
	}
	if length > 100000 {
		return err_new(.invalid_operation, 'range has too many elements')
	}
	mut result := []Value{cap: int(length)}
	if step > 0 {
		for i := start; i < stop; i += step {
			result << Value.from_int(i)
		}
	} else {
		for i := start; i > stop; i += step {
			result << Value.from_int(i)
		}
	}
	return Value.from_iterator('range', result)
}

fn fn_dict(mut _ State, args []Value, kwargs map[string]Value) !Value {
	mut result := map[string]Value{}
	if args.len > 0 {
		if m := args[0].as_map() {
			for k, v in m {
				result[k] = v
			}
		} else if items := args[0].iter() {
			for item in items {
				if pair := item.as_slice() {
					if pair.len == 2 {
						if k := pair[0].as_string() {
							result[k] = pair[1]
						}
					}
				}
			}
		}
	}
	for k, v in kwargs {
		result[k] = v
	}
	return Value.from_map(result)
}

@[heap]
struct CyclerData {
mut:
	items []Value
	index int
}

struct CyclerObject {
	ObjectBase
	data &CyclerData
}

fn (c &CyclerObject) get_attr(name string) Value {
	match name {
		'next' {
			return Value.from_object(&CyclerNext{
				data: c.data
			})
		}
		'current' {
			if c.data.items.len == 0 {
				return Value.undefined()
			}
			idx := if c.data.index == 0 { c.data.items.len } else { c.data.index }
			return c.data.items[idx - 1]
		}
		'reset' {
			return Value.from_object(&CyclerReset{
				data: c.data
			})
		}
		else {
			return Value.undefined()
		}
	}
}

struct CyclerNext {
	ObjectBase
	data &CyclerData
}

fn (c &CyclerNext) is_callable() bool {
	return true
}

fn (c &CyclerNext) call(_ []Value, _ map[string]Value) !Value {
	mut d := unsafe { c.data }
	if d.items.len == 0 {
		return Value.undefined()
	}
	result := d.items[d.index]
	d.index = (d.index + 1) % d.items.len
	return result
}

struct CyclerReset {
	ObjectBase
	data &CyclerData
}

fn (c &CyclerReset) is_callable() bool {
	return true
}

fn (c &CyclerReset) call(_ []Value, _ map[string]Value) !Value {
	mut d := unsafe { c.data }
	d.index = 0
	return Value.undefined()
}

fn fn_cycler(mut _ State, args []Value, _ map[string]Value) !Value {
	return Value.from_object(&CyclerObject{
		data: &CyclerData{
			items: args
		}
	})
}

@[heap]
struct JoinerData {
mut:
	first bool
}

struct JoinerCallable {
	ObjectBase
	sep  string
	data &JoinerData
}

fn (j &JoinerCallable) is_callable() bool {
	return true
}

fn (j &JoinerCallable) call(_ []Value, _ map[string]Value) !Value {
	mut d := unsafe { j.data }
	if d.first {
		d.first = false
		return Value.from_string('')
	}
	return Value.from_string(j.sep)
}

fn (j &JoinerCallable) to_str() string {
	return '<joiner>'
}

fn fn_joiner(mut _ State, args []Value, _ map[string]Value) !Value {
	mut sep := ', '
	if args.len > 0 {
		if s := args[0].as_string() {
			sep = s
		}
	}
	return Value.from_object(&JoinerCallable{
		sep:  sep
		data: &JoinerData{
			first: true
		}
	})
}

@[heap]
struct NamespaceData {
mut:
	data map[string]Value
}

// NamespaceObject is the mutable object returned by `namespace()`.
struct NamespaceObject {
	ObjectBase
	ns &NamespaceData
}

fn (n &NamespaceObject) get_attr(name string) Value {
	return n.ns.data[name] or { Value.undefined() }
}

fn (n &NamespaceObject) set_attr(name string, v Value) bool {
	mut ns := unsafe { n.ns }
	ns.data[name] = v
	return true
}

fn (n &NamespaceObject) to_str() string {
	return Value.from_map(n.ns.data).str()
}

fn (n &NamespaceObject) to_map() ?map[string]Value {
	return n.ns.data
}

fn fn_namespace(mut _ State, args []Value, kwargs map[string]Value) !Value {
	mut ns := &NamespaceData{}
	if args.len > 0 {
		if m := args[0].as_map() {
			for k, v in m {
				ns.data[k] = v
			}
		} else if !args[0].is_undefined() && !args[0].is_none() {
			return err_new(.invalid_operation, 'namespace expects a mapping')
		}
	}
	for k, v in kwargs {
		ns.data[k] = v
	}
	return Value.from_object(&NamespaceObject{
		ns: ns
	})
}

fn fn_debug(mut state State, args []Value, _ map[string]Value) !Value {
	if args.len > 0 {
		return Value.from_string(args.map(it.repr()).join(', '))
	}
	mut parts := ['State {', '  name: ${go_quote(state.name)},', '  current variables: {']
	for i := state.scopes.len - 1; i >= 0; i-- {
		vars := state.scopes[i].vars
		for k in value_sorted_keys(vars) {
			parts << '    ${k}: ${vars[k].repr()},'
		}
	}
	if o := state.root_context.obj {
		if keys := o.keys() {
			mut sorted := keys.clone()
			sorted.sort()
			for k in sorted {
				parts << '    ${k}: ${state.root_context.get_attr(k).repr()},'
			}
		}
	}
	parts << '  }'
	parts << '}'
	return Value.from_string(parts.join('\n'))
}

fn go_quote(s string) string {
	mut out := '"'
	for r in s.runes() {
		out += match r {
			`"` { '\\"' }
			`\\` { '\\\\' }
			`\n` { '\\n' }
			`\t` { '\\t' }
			`\r` { '\\r' }
			else { r.str() }
		}
	}
	return out + '"'
}

fn fn_lipsum(mut _ State, args []Value, kwargs map[string]Value) !Value {
	mut n := i64(5)
	if args.len > 0 {
		if nn := args[0].as_int() {
			n = nn
		}
	}
	if nn := kwargs['n'] {
		if v := nn.as_int() {
			n = v
		}
	}
	lorem := 'Lorem ipsum dolor sit amet, consectetur adipiscing elit. ' +
		'Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. ' +
		'Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris. '
	mut parts := []string{}
	for _ in 0 .. n {
		parts << lorem
	}
	return Value.from_safe_string('<p>' + parts.join('\n\n') + '</p>')
}
