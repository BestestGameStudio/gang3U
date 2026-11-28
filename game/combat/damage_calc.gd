class_name DamageCalc
extends RefCounted
## The one damage path for every hit, either direction. Order: summed AMP,
## then CRIT, then REDUCTION. The attacker contributes AMP and CRIT, the
## receiver contributes REDUCTION; null collections count as empty.
##
## Crit chance is not capped (#206): it resolves into a rolled crit tier per
## hit. Each full 1.0 of chance guarantees one tier and the remaining fraction
## rolls for one more (1.3 -> 70% tier 1, 30% tier 2). The rolled tier drives
## the damage via crit_factor().

static func compute(base: float, attacker: DamageModifiers, receiver: DamageModifiers, rng: RandomNumberGenerator) -> DamageResult:
	var amp: float = 0.0
	var crit_chance: float = 0.0
	if attacker != null:
		for m in attacker.items():
			match m.stage:
				DamageModifier.Stage.AMP:
					amp += m.amount
				DamageModifier.Stage.CRIT:
					crit_chance += m.chance
	var reduction_factor: float = 1.0
	if receiver != null:
		for m in receiver.items():
			if m.stage == DamageModifier.Stage.REDUCTION:
				reduction_factor *= 1.0 - m.amount
			elif m.stage == DamageModifier.Stage.INCOMING_CRIT:
				crit_chance += m.chance
	reduction_factor = maxf(reduction_factor, 0.0)

	var result := DamageResult.new()
	result.crit_tier = roll_crit_tier(crit_chance, rng)
	result.crit = result.crit_tier > 0
	var total: float = base * (1.0 + amp)
	total *= crit_factor(result.crit_tier)
	total *= reduction_factor
	# Truncation, matching the implicit float -> int conversion that
	# apply_damage(spell.damage) used before this path existed.
	result.amount = int(total)
	return result

## Full 1.0s of chance are guaranteed tiers; the fraction rolls for one more.
## A chance with no fractional part (0.0, 1.0, 2.0...) never advances the rng,
## so seeded runs stay stable as modifier sources come and go.
static func roll_crit_tier(chance: float, rng: RandomNumberGenerator) -> int:
	if chance <= 0.0:
		return 0
	var guaranteed: int = int(floorf(chance))
	var fraction: float = chance - guaranteed
	# Snap float noise from summed chances (e.g. 0.1 + 0.2 + 0.7).
	if is_equal_approx(fraction, 1.0):
		return guaranteed + 1
	if is_zero_approx(fraction):
		return guaranteed
	return guaranteed + (1 if rng.randf() < fraction else 0)

## #904: one global x2 baseline. Tier is the cumulative chance roll;
## each tier adds one base damage again: x1/x2/x3/x4 at tiers 0/1/2/3.
static func crit_factor(tier: int) -> float:
	return 1.0 + maxi(tier, 0)
