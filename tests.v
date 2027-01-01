module j2

fn test_defined(mut _ State, val Value, _ []Value) !bool {
	return !val.is_undefined()
}

fn test_undefined(mut _ State, val Value, _ []Value) !bool {
	return val.is_undefined()
}

fn test_none(mut _ State, val Value, _ []Value) !bool {
	return val.is_none()
}

fn test_true(mut _ State, val Value, _ []Value) !bool {
	return val.as_bool() or { false }
}

fn test_false(mut _ State, val Value, _ []Value) !bool {
	if b := val.as_bool() {
		return !b
	}
	return false
}

fn test_odd(mut _ State, val Value, args []Value) !bool {
	if args.len > 0 {
		return err_new(.invalid_operation, 'odd test expects no arguments')
	}
	if i := val.as_int() {
		return i % 2 != 0
	}
	return false
}

fn test_even(mut _ State, val Value, args []Value) !bool {
	if args.len > 0 {
		return err_new(.invalid_operation, 'even test expects no arguments')
	}
	if i := val.as_int() {
		return i % 2 == 0
	}
	return false
}

fn test_divisibleby(mut _ State, val Value, args []Value) !bool {
	if args.len < 1 {
		return error('divisibleby test requires argument')
	}
	if i := val.as_int() {
		if d := args[0].as_int() {
			if d != 0 {
				if d == -1 {
					return true
				}
				return i % d == 0
			}
		}
	}
	return false
}

fn test_eq(mut _ State, val Value, args []Value) !bool {
	if args.len < 1 {
		return false
	}
	return val.equal(args[0])
}

fn test_ne(mut _ State, val Value, args []Value) !bool {
	if args.len < 1 {
		return false
	}
	return !val.equal(args[0])
}

fn compare_test(val Value, args []Value, check fn (int) bool) bool {
	if args.len < 1 {
		return false
	}
	if cmp := val.compare(args[0]) {
		return check(cmp)
	}
	return false
}

fn test_lt(mut _ State, val Value, args []Value) !bool {
	return compare_test(val, args, fn (c int) bool {
		return c < 0
	})
}

fn test_le(mut _ State, val Value, args []Value) !bool {
	return compare_test(val, args, fn (c int) bool {
		return c <= 0
	})
}

fn test_gt(mut _ State, val Value, args []Value) !bool {
	return compare_test(val, args, fn (c int) bool {
		return c > 0
	})
}

fn test_ge(mut _ State, val Value, args []Value) !bool {
	return compare_test(val, args, fn (c int) bool {
		return c >= 0
	})
}

fn test_in(mut state State, val Value, args []Value) !bool {
	if args.len < 1 {
		return false
	}
	container := args[0]
	if container.is_undefined() && state.is_strict_or_semi_strict()
		&& !container.is_silent_undefined() {
		return err_new(.undefined_var, 'undefined value')
	}
	return container.contains(val)
}

fn test_string(mut _ State, val Value, _ []Value) !bool {
	return val.kind == .string_
}

fn test_number(mut _ State, val Value, _ []Value) !bool {
	return val.kind == .number || val.kind == .bool_
}

fn test_integer(mut _ State, val Value, _ []Value) !bool {
	if _ := val.as_int() {
		return val.is_actual_int()
	}
	return false
}

fn test_float(mut _ State, val Value, _ []Value) !bool {
	return val.is_actual_float()
}

fn test_boolean(mut _ State, val Value, _ []Value) !bool {
	return val.kind == .bool_
}

fn test_safe(mut _ State, val Value, _ []Value) !bool {
	return val.is_safe()
}

fn test_sameas(mut _ State, val Value, args []Value) !bool {
	if args.len < 1 {
		return false
	}
	return val.same_as(args[0])
}

fn test_lower(mut _ State, val Value, _ []Value) !bool {
	s := val.as_string() or { return false }
	mut has_cased := false
	for r in s.runes() {
		if rune_is_upper(r) {
			return false
		}
		has_cased = has_cased || rune_is_lower(r)
	}
	return has_cased
}

fn test_upper(mut _ State, val Value, _ []Value) !bool {
	s := val.as_string() or { return false }
	mut has_cased := false
	for r in s.runes() {
		if rune_is_lower(r) {
			return false
		}
		has_cased = has_cased || rune_is_upper(r)
	}
	return has_cased
}

fn test_filter(mut state State, val Value, _ []Value) !bool {
	name := val.as_string() or { return false }
	if _ := state.get_filter(name) {
		return true
	}
	return false
}

fn test_test(mut state State, val Value, _ []Value) !bool {
	name := val.as_string() or { return false }
	if _ := state.get_test(name) {
		return true
	}
	return false
}

fn test_sequence(mut _ State, val Value, _ []Value) !bool {
	return val.is_undefined() || val.kind == .seq
}

fn test_mapping(mut _ State, val Value, _ []Value) !bool {
	return val.kind == .map_
}

fn test_iterable(mut _ State, val Value, _ []Value) !bool {
	if val.is_undefined() {
		return true
	}
	if _ := val.iter() {
		return true
	}
	return false
}

fn test_startingwith(mut _ State, val Value, args []Value) !bool {
	if args.len < 1 {
		return false
	}
	if s := val.as_string() {
		if prefix := args[0].as_string() {
			return s.starts_with(prefix)
		}
	}
	return false
}

fn test_endingwith(mut _ State, val Value, args []Value) !bool {
	if args.len < 1 {
		return false
	}
	if s := val.as_string() {
		if suffix := args[0].as_string() {
			return s.ends_with(suffix)
		}
	}
	return false
}

fn test_containing(mut _ State, val Value, args []Value) !bool {
	if args.len < 1 {
		return false
	}
	return val.contains(args[0])
}
