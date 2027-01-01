module j2

@[heap]
struct FuelTracker {
	initial u64
mut:
	remaining i64
}

fn new_fuel_tracker(fuel u64) &FuelTracker {
	capped := if fuel > u64(max_i64) { u64(max_i64) } else { fuel }
	return &FuelTracker{
		initial:   capped
		remaining: i64(capped)
	}
}

fn (mut f FuelTracker) consume(amount i64) ! {
	if amount == 0 {
		return
	}
	f.remaining -= amount
	if f.remaining <= 0 {
		return new_error(.out_of_fuel, 'out of fuel')
	}
}

fn (f &FuelTracker) remaining_fuel() u64 {
	if f.remaining <= 0 {
		return 0
	}
	return u64(f.remaining)
}

fn (f &FuelTracker) consumed_fuel() u64 {
	remaining := f.remaining_fuel()
	if remaining >= f.initial {
		return 0
	}
	return f.initial - remaining
}
