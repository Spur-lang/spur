/-!
# Verified Bitmath Kernel Proofs (`kernels/bitmath.spur`)

Proves bit-exact round-trip, zero normalization, and total-order preservation for:
- 21-bit 3D Morton Z-order dilation (`partByTwo21`), compaction (`compactByTwo21`),
  encoding (`mortonEncodeTriple`), and decoding (`mortonDecodeTriple`).
- IEEE-754 binary64 and binary32 order-preserving sort keys
  (`float64BitsToSortKey` / `sortKeyToFloat64Bits`,
   `float32BitsToSortKey` / `sortKeyToFloat32Bits`).

Pure foundational proofs (dependencies ⊆ `{propext, Classical.choice, Quot.sound}`).
-/

namespace Spur.Bitmath

structure MortonTriple where
  first : BitVec 32
  second : BitVec 32
  third : BitVec 32
  deriving DecidableEq, Repr

def partByTwo21 (value : BitVec 32) : BitVec 64 :=
  let b0 := BitVec.setWidth 64 value &&& 0x00000000001FFFFF#64
  let b1 := (b0 ||| (b0 <<< 32)) &&& 0x001F00000000FFFF#64
  let b2 := (b1 ||| (b1 <<< 16)) &&& 0x001F0000FF0000FF#64
  let b3 := (b2 ||| (b2 <<< 8))  &&& 0x100F00F00F00F00F#64
  let b4 := (b3 ||| (b3 <<< 4))  &&& 0x10C30C30C30C30C3#64
  (b4 ||| (b4 <<< 2)) &&& 0x1249249249249249#64

def compactByTwo21 (code : BitVec 64) : BitVec 32 :=
  let b0 := code &&& 0x1249249249249249#64
  let b1 := (b0 ^^^ (b0 >>> 2))  &&& 0x10C30C30C30C30C3#64
  let b2 := (b1 ^^^ (b1 >>> 4))  &&& 0x100F00F00F00F00F#64
  let b3 := (b2 ^^^ (b2 >>> 8))  &&& 0x001F0000FF0000FF#64
  let b4 := (b3 ^^^ (b3 >>> 16)) &&& 0x001F00000000FFFF#64
  let b5 := (b4 ^^^ (b4 >>> 32)) &&& 0x00000000001FFFFF#64
  BitVec.setWidth 32 b5

def mortonEncodeTriple (point : MortonTriple) : BitVec 64 :=
  partByTwo21 point.first ||| (partByTwo21 point.second <<< 1) ||| (partByTwo21 point.third <<< 2)

def mortonDecodeTriple (code : BitVec 64) : MortonTriple :=
  { first := compactByTwo21 code
    second := compactByTwo21 (code >>> 1)
    third := compactByTwo21 (code >>> 2) }

def float64BitsToSortKey (bits : BitVec 64) : BitVec 64 :=
  if bits == 0x8000000000000000#64 then
    0x8000000000000000#64
  else if (bits &&& 0x8000000000000000#64) != 0#64 then
    ~~~bits
  else
    bits ^^^ 0x8000000000000000#64

def sortKeyToFloat64Bits (key : BitVec 64) : BitVec 64 :=
  if (key &&& 0x8000000000000000#64) != 0#64 then
    key ^^^ 0x8000000000000000#64
  else
    ~~~key

def float32BitsToSortKey (bits : BitVec 32) : BitVec 32 :=
  if bits == 0x80000000#32 then
    0x80000000#32
  else if (bits &&& 0x80000000#32) != 0#32 then
    ~~~bits
  else
    bits ^^^ 0x80000000#32

def sortKeyToFloat32Bits (key : BitVec 32) : BitVec 32 :=
  if (key &&& 0x80000000#32) != 0#32 then
    key ^^^ 0x80000000#32
  else
    ~~~key

/-! ## Bit-level characterization of `partByTwo21` and `compactByTwo21` -/

private theorem partByTwo21_getLsbD (value : BitVec 32) (i : Nat) (hi : i < 64) :
    (partByTwo21 value).getLsbD i =
      (decide (i < 63 ∧ i % 3 = 0) && value.getLsbD (i / 3)) := by
  unfold partByTwo21
  have hcases : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 ∨ i = 5 ∨ i = 6 ∨ i = 7 ∨
                i = 8 ∨ i = 9 ∨ i = 10 ∨ i = 11 ∨ i = 12 ∨ i = 13 ∨ i = 14 ∨ i = 15 ∨
                i = 16 ∨ i = 17 ∨ i = 18 ∨ i = 19 ∨ i = 20 ∨ i = 21 ∨ i = 22 ∨ i = 23 ∨
                i = 24 ∨ i = 25 ∨ i = 26 ∨ i = 27 ∨ i = 28 ∨ i = 29 ∨ i = 30 ∨ i = 31 ∨
                i = 32 ∨ i = 33 ∨ i = 34 ∨ i = 35 ∨ i = 36 ∨ i = 37 ∨ i = 38 ∨ i = 39 ∨
                i = 40 ∨ i = 41 ∨ i = 42 ∨ i = 43 ∨ i = 44 ∨ i = 45 ∨ i = 46 ∨ i = 47 ∨
                i = 48 ∨ i = 49 ∨ i = 50 ∨ i = 51 ∨ i = 52 ∨ i = 53 ∨ i = 54 ∨ i = 55 ∨
                i = 56 ∨ i = 57 ∨ i = 58 ∨ i = 59 ∨ i = 60 ∨ i = 61 ∨ i = 62 ∨ i = 63 := by
    omega
  rcases hcases with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                     rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                     rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                     rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                     rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                     rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                     rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                     rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
  simp

private theorem compactByTwo21_getLsbD (code : BitVec 64) (i : Nat) (hi : i < 32) :
    (compactByTwo21 code).getLsbD i =
      (decide (i < 21) && code.getLsbD (3 * i)) := by
  unfold compactByTwo21
  have hcases : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 ∨ i = 5 ∨ i = 6 ∨ i = 7 ∨
                i = 8 ∨ i = 9 ∨ i = 10 ∨ i = 11 ∨ i = 12 ∨ i = 13 ∨ i = 14 ∨ i = 15 ∨
                i = 16 ∨ i = 17 ∨ i = 18 ∨ i = 19 ∨ i = 20 ∨ i = 21 ∨ i = 22 ∨ i = 23 ∨
                i = 24 ∨ i = 25 ∨ i = 26 ∨ i = 27 ∨ i = 28 ∨ i = 29 ∨ i = 30 ∨ i = 31 := by
    omega
  rcases hcases with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                     rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                     rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                     rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
  simp

theorem compactByTwo21_partByTwo21 (value : BitVec 32) :
    compactByTwo21 (partByTwo21 value) = value &&& 0x001FFFFF#32 := by
  ext k hk
  simp only [← BitVec.getLsbD_eq_getElem]
  rw [compactByTwo21_getLsbD _ k hk]
  by_cases h21 : k < 21
  · have h3k : 3 * k < 64 := by omega
    rw [partByTwo21_getLsbD value (3 * k) h3k]
    have hdiv : 3 * k / 3 = k := by omega
    have hmod : 3 * k % 3 = 0 := by omega
    have h63 : 3 * k < 63 := by omega
    have hmask : (0x001FFFFF#32).getLsbD k = true := by
      have : k = 0 ∨ k = 1 ∨ k = 2 ∨ k = 3 ∨ k = 4 ∨ k = 5 ∨ k = 6 ∨
             k = 7 ∨ k = 8 ∨ k = 9 ∨ k = 10 ∨ k = 11 ∨ k = 12 ∨ k = 13 ∨
             k = 14 ∨ k = 15 ∨ k = 16 ∨ k = 17 ∨ k = 18 ∨ k = 19 ∨ k = 20 := by omega
      rcases this with rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                       rfl | rfl | rfl | rfl | rfl | rfl | rfl |
                       rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl
    simp [h21, h63, hmod, hdiv, hmask]
  · have hmask : (0x001FFFFF#32).getLsbD k = false := by
      have : k = 21 ∨ k = 22 ∨ k = 23 ∨ k = 24 ∨ k = 25 ∨ k = 26 ∨
             k = 27 ∨ k = 28 ∨ k = 29 ∨ k = 30 ∨ k = 31 := by omega
      rcases this with rfl | rfl | rfl | rfl | rfl | rfl |
                       rfl | rfl | rfl | rfl | rfl <;> rfl
    simp [h21, hmask]

private theorem bit21_getLsbD_high (v : BitVec 32) (hv : v.toNat < 2 ^ 21) (k : Nat) (hk : 21 ≤ k) :
    v.getLsbD k = false := by
  change v.toNat.testBit k = false
  exact Nat.testBit_lt_two_pow (Nat.lt_of_lt_of_le hv (Nat.pow_le_pow_right (by decide) hk))

theorem mortonDecode_mortonEncode (point : MortonTriple)
    (h1 : point.first.toNat < 2 ^ 21)
    (h2 : point.second.toNat < 2 ^ 21)
    (h3 : point.third.toNat < 2 ^ 21) :
    mortonDecodeTriple (mortonEncodeTriple point) = point := by
  cases point with
  | mk p1 p2 p3 =>
    simp only [mortonDecodeTriple, mortonEncodeTriple, MortonTriple.mk.injEq]
    refine ⟨?_, ?_, ?_⟩
    · ext k hk
      simp only [← BitVec.getLsbD_eq_getElem]
      rw [compactByTwo21_getLsbD _ k hk]
      by_cases h21 : k < 21
      · have hlt : 3 * k < 64 := by omega
        simp only [h21, decide_true, Bool.true_and, BitVec.getLsbD_or, BitVec.getLsbD_shiftLeft]
        rw [partByTwo21_getLsbD p1 (3 * k) hlt]
        have hmod1 : (3 * k) % 3 = 0 := by omega
        have hdiv1 : (3 * k) / 3 = k := by omega
        by_cases hk0 : k = 0
        · subst hk0; simp
        · have hlt1 : 3 * k - 1 < 64 := by omega
          have hlt2 : 3 * k - 2 < 64 := by omega
          rw [partByTwo21_getLsbD p2 (3 * k - 1) hlt1, partByTwo21_getLsbD p3 (3 * k - 2) hlt2]
          have hm2 : (3 * k - 1) % 3 ≠ 0 := by omega
          have hm3 : (3 * k - 2) % 3 ≠ 0 := by omega
          have h63 : 3 * k < 63 := by omega
          simp [h63, hmod1, hdiv1, hm2, hm3]
      · simp [h21, bit21_getLsbD_high p1 h1 k (by omega)]
    · ext k hk
      simp only [← BitVec.getLsbD_eq_getElem]
      rw [compactByTwo21_getLsbD _ k hk]
      by_cases h21 : k < 21
      · simp only [h21, decide_true, Bool.true_and, BitVec.getLsbD_ushiftRight, BitVec.getLsbD_or, BitVec.getLsbD_shiftLeft]
        have hltA : 1 + 3 * k < 64 := by omega
        have hltB : 1 + 3 * k - 1 < 64 := by omega
        rw [partByTwo21_getLsbD p1 (1 + 3 * k) hltA, partByTwo21_getLsbD p2 (1 + 3 * k - 1) hltB]
        have hm1 : (1 + 3 * k) % 3 ≠ 0 := by omega
        have hm2 : (1 + 3 * k - 1) % 3 = 0 := by omega
        have hdiv2 : (1 + 3 * k - 1) / 3 = k := by omega
        have h63 : 1 + 3 * k - 1 < 63 := by omega
        by_cases hk0 : k = 0
        · subst hk0; simp
        · have hltC : 1 + 3 * k - 2 < 64 := by omega
          rw [partByTwo21_getLsbD p3 (1 + 3 * k - 2) hltC]
          have hm3 : (1 + 3 * k - 2) % 3 ≠ 0 := by omega
          have h3k63 : 3 * k < 63 := by omega
          simp [hm3, hltA, h3k63]
      · simp [h21, bit21_getLsbD_high p2 h2 k (by omega)]
    · ext k hk
      simp only [← BitVec.getLsbD_eq_getElem]
      rw [compactByTwo21_getLsbD _ k hk]
      by_cases h21 : k < 21
      · simp only [h21, decide_true, Bool.true_and, BitVec.getLsbD_ushiftRight, BitVec.getLsbD_or, BitVec.getLsbD_shiftLeft]
        have hltA : 2 + 3 * k < 64 := by omega
        have hltB : 2 + 3 * k - 1 < 64 := by omega
        have hltC : 2 + 3 * k - 2 < 64 := by omega
        rw [partByTwo21_getLsbD p1 (2 + 3 * k) hltA, partByTwo21_getLsbD p2 (2 + 3 * k - 1) hltB,
            partByTwo21_getLsbD p3 (2 + 3 * k - 2) hltC]
        have hnotlt2 : ¬ (2 + 3 * k < 2) := by omega
        have h3k63 : 3 * k < 63 := by omega
        simp [hltA, hnotlt2, h3k63]
      · simp [h21, bit21_getLsbD_high p3 h3 k (by omega)]

theorem mortonEncode_mortonDecode (code : BitVec 64) (h63 : code.toNat < 2 ^ 63) :
    mortonEncodeTriple (mortonDecodeTriple code) = code := by
  ext k hk
  simp only [← BitVec.getLsbD_eq_getElem, mortonEncodeTriple, mortonDecodeTriple,
             BitVec.getLsbD_or, BitVec.getLsbD_shiftLeft]
  by_cases h63k : k = 63
  · subst h63k
    rw [partByTwo21_getLsbD _ 63 (by omega), partByTwo21_getLsbD _ 62 (by omega), partByTwo21_getLsbD _ 61 (by omega)]
    have hbit63 : code.getLsbD 63 = false := by
      change code.toNat.testBit 63 = false
      exact Nat.testBit_lt_two_pow h63
    simp [-BitVec.getLsbD_eq_getElem, hbit63]
  · have hk63 : k < 63 := by omega
    rw [partByTwo21_getLsbD _ k hk]
    have hrem : k % 3 = 0 ∨ k % 3 = 1 ∨ k % 3 = 2 := by omega
    rcases hrem with h0 | h1 | h2
    · have hdiv21 : k / 3 < 21 := by omega
      have hdiv32 : k / 3 < 32 := by omega
      rw [compactByTwo21_getLsbD code (k / 3) hdiv32]
      have hmul : 3 * (k / 3) = k := by omega
      by_cases hk0 : k = 0
      · subst hk0; simp
      · rw [partByTwo21_getLsbD _ (k - 1) (by omega), partByTwo21_getLsbD _ (k - 2) (by omega)]
        have hm1 : (k - 1) % 3 ≠ 0 := by omega
        have hm2 : (k - 2) % 3 ≠ 0 := by omega
        simp [hk63, h0, hdiv21, hmul, hm1, hm2]
    · have hnotlt1 : ¬ (k < 1) := by omega
      have hdiv21 : (k - 1) / 3 < 21 := by omega
      have hdiv32 : (k - 1) / 3 < 32 := by omega
      rw [partByTwo21_getLsbD _ (k - 1) (by omega), compactByTwo21_getLsbD (code >>> 1) ((k - 1) / 3) hdiv32]
      have hmul : 1 + 3 * ((k - 1) / 3) = k := by omega
      have hm1 : (k - 1) % 3 = 0 := by omega
      have hk1 : k - 1 < 63 := by omega
      by_cases hkEq1 : k = 1
      · subst hkEq1; simp
      · rw [partByTwo21_getLsbD _ (k - 2) (by omega)]
        have hm2 : (k - 2) % 3 ≠ 0 := by omega
        simp [hk, hk63, h1, hnotlt1, hdiv21, hm1, hk1, hm2, hmul]
    · have hnotlt2 : ¬ (k < 2) := by omega
      have hdiv21 : (k - 2) / 3 < 21 := by omega
      have hdiv32 : (k - 2) / 3 < 32 := by omega
      rw [partByTwo21_getLsbD _ (k - 1) (by omega), partByTwo21_getLsbD _ (k - 2) (by omega),
          compactByTwo21_getLsbD (code >>> 2) ((k - 2) / 3) hdiv32]
      have hmul : 2 + 3 * ((k - 2) / 3) = k := by omega
      have hm1 : (k - 1) % 3 ≠ 0 := by omega
      have hm2 : (k - 2) % 3 = 0 := by omega
      have hk2 : k - 2 < 63 := by omega
      simp [hk, hk63, h2, hnotlt2, hdiv21, hm1, hm2, hk2, hmul]

/-! ## IEEE-754 Float Sort Key Proofs (64-bit & 32-bit) -/

theorem float64SortKey_negZero_eq_posZero :
    float64BitsToSortKey 0x8000000000000000#64 = float64BitsToSortKey 0x0000000000000000#64 := by
  decide

theorem float32SortKey_negZero_eq_posZero :
    float32BitsToSortKey 0x80000000#32 = float32BitsToSortKey 0x00000000#32 := by
  decide

private theorem and_sign64_eq_zero_iff (b : BitVec 64) :
    (b &&& 0x8000000000000000#64 = 0#64) ↔ b.toNat < 2 ^ 63 := by
  constructor
  · intro h
    have h63 : b.getLsbD 63 = false := by
      have hbit := congrArg (fun x => x.getLsbD 63) h
      simp at hbit
      exact hbit
    have hlt := b.isLt
    change b.toNat.testBit 63 = false at h63
    have hdiv : b.toNat / 2 ^ 63 % 2 = 0 := by
      simpa [Nat.testBit_eq_decide_div_mod_eq] using h63
    omega
  · intro h
    ext k hk
    simp only [← BitVec.getLsbD_eq_getElem, BitVec.getLsbD_and, BitVec.getLsbD_zero]
    by_cases hk63 : k = 63
    · subst hk63
      have hbit : b.getLsbD 63 = false := by
        change b.toNat.testBit 63 = false
        exact Nat.testBit_lt_two_pow h
      simp [-BitVec.getLsbD_eq_getElem, hbit]
    · have hmask : (0x8000000000000000#64).getLsbD k = false := by
        change (0x8000000000000000#64).toNat.testBit k = false
        have hnat : (0x8000000000000000#64).toNat = 2 ^ 63 := by decide
        rw [hnat, Nat.testBit_two_pow]
        simp [Ne.symm hk63]
      simp [hmask]

private theorem and_sign32_eq_zero_iff (b : BitVec 32) :
    (b &&& 0x80000000#32 = 0#32) ↔ b.toNat < 2 ^ 31 := by
  constructor
  · intro h
    have h31 : b.getLsbD 31 = false := by
      have hbit := congrArg (fun x => x.getLsbD 31) h
      simp at hbit
      exact hbit
    have hlt := b.isLt
    change b.toNat.testBit 31 = false at h31
    have hdiv : b.toNat / 2 ^ 31 % 2 = 0 := by
      simpa [Nat.testBit_eq_decide_div_mod_eq] using h31
    omega
  · intro h
    ext k hk
    simp only [← BitVec.getLsbD_eq_getElem, BitVec.getLsbD_and, BitVec.getLsbD_zero]
    by_cases hk31 : k = 31
    · subst hk31
      have hbit : b.getLsbD 31 = false := by
        change b.toNat.testBit 31 = false
        exact Nat.testBit_lt_two_pow h
      simp [-BitVec.getLsbD_eq_getElem, hbit]
    · have hmask : (0x80000000#32).getLsbD k = false := by
        change (0x80000000#32).toNat.testBit k = false
        have hnat : (0x80000000#32).toNat = 2 ^ 31 := by decide
        rw [hnat, Nat.testBit_two_pow]
        simp [Ne.symm hk31]
      simp [hmask]

private theorem testBit_add_two_pow_of_lt (n m k : Nat) (hn : n < 2 ^ m) :
    (n + 2 ^ m).testBit k = if k = m then true else n.testBit k := by
  by_cases hkm : k = m
  · subst hkm
    rw [Nat.testBit_eq_decide_div_mod_eq]
    have hdiv : (n + 2 ^ k) / 2 ^ k = 1 := by
      rw [Nat.add_div_right _ (Nat.two_pow_pos k), Nat.div_eq_of_lt hn]
    simp [hdiv]
  · simp only [hkm, ↓reduceIte]
    by_cases hlt : k < m
    · rw [Nat.testBit_eq_decide_div_mod_eq, Nat.testBit_eq_decide_div_mod_eq]
      have hpow : 2 ^ m = 2 ^ (m - k) * 2 ^ k := by
        rw [← Nat.pow_add, Nat.sub_add_cancel (Nat.le_of_lt hlt)]
      rw [hpow, Nat.add_mul_div_right _ _ (Nat.two_pow_pos k)]
      have h2 : 2 ∣ 2 ^ (m - k) := by
        have hsub : m - k = (m - k - 1) + 1 := by omega
        rw [hsub, Nat.pow_succ]
        exact Nat.dvd_mul_left 2 _
      obtain ⟨q, hq⟩ := h2
      rw [hq, Nat.add_mul_mod_self_left]
    · have hgt : m < k := by omega
      have h1 : n + 2 ^ m < 2 ^ k := by
        have hpow : 2 ^ (m + 1) ≤ 2 ^ k := Nat.pow_le_pow_right (by decide) hgt
        rw [Nat.pow_succ] at hpow
        omega
      have h2 : n < 2 ^ k := by omega
      rw [Nat.testBit_lt_two_pow h1, Nat.testBit_lt_two_pow h2]

private theorem xor_sign64_toNat (b : BitVec 64) (h : b.toNat < 2 ^ 63) :
    (b ^^^ 0x8000000000000000#64).toNat = b.toNat + 2 ^ 63 := by
  have heq : b ^^^ 0x8000000000000000#64 = BitVec.ofNat 64 (b.toNat + 2 ^ 63) := by
    ext k hk
    simp only [← BitVec.getLsbD_eq_getElem, BitVec.getLsbD_xor, BitVec.getLsbD_ofNat, hk, decide_true, Bool.true_and]
    rw [testBit_add_two_pow_of_lt b.toNat 63 k h]
    change (b.toNat.testBit k ^^ (0x8000000000000000#64).toNat.testBit k) = _
    have hnat : (0x8000000000000000#64).toNat = 2 ^ 63 := by decide
    rw [hnat, Nat.testBit_two_pow]
    by_cases hk63 : k = 63
    · subst hk63
      have hb63 : b.toNat.testBit 63 = false := Nat.testBit_lt_two_pow h
      simp [hb63]
    · simp [hk63, Ne.symm hk63]
  rw [heq, BitVec.toNat_ofNat]
  omega

private theorem xor_sign32_toNat (b : BitVec 32) (h : b.toNat < 2 ^ 31) :
    (b ^^^ 0x80000000#32).toNat = b.toNat + 2 ^ 31 := by
  have heq : b ^^^ 0x80000000#32 = BitVec.ofNat 32 (b.toNat + 2 ^ 31) := by
    ext k hk
    simp only [← BitVec.getLsbD_eq_getElem, BitVec.getLsbD_xor, BitVec.getLsbD_ofNat, hk, decide_true, Bool.true_and]
    rw [testBit_add_two_pow_of_lt b.toNat 31 k h]
    change (b.toNat.testBit k ^^ (0x80000000#32).toNat.testBit k) = _
    have hnat : (0x80000000#32).toNat = 2 ^ 31 := by decide
    rw [hnat, Nat.testBit_two_pow]
    by_cases hk31 : k = 31
    · subst hk31
      have hb31 : b.toNat.testBit 31 = false := Nat.testBit_lt_two_pow h
      simp [hb31]
    · simp [hk31, Ne.symm hk31]
  rw [heq, BitVec.toNat_ofNat]
  omega

private theorem not64_toNat (b : BitVec 64) : (~~~b).toNat = 2 ^ 64 - 1 - b.toNat :=
  BitVec.toNat_not

private theorem not32_toNat (b : BitVec 32) : (~~~b).toNat = 2 ^ 32 - 1 - b.toNat :=
  BitVec.toNat_not

theorem float64SortKey_roundTrip (bits : BitVec 64) (hne : bits ≠ 0x8000000000000000#64) :
    sortKeyToFloat64Bits (float64BitsToSortKey bits) = bits := by
  unfold float64BitsToSortKey sortKeyToFloat64Bits
  have hbeq : (bits == 0x8000000000000000#64) = false := beq_false_of_ne hne
  simp only [hbeq, Bool.false_eq_true, ↓reduceIte]
  by_cases hneg : bits.toNat < 2 ^ 63
  · have hzero : bits &&& 0x8000000000000000#64 = 0#64 := (and_sign64_eq_zero_iff bits).mpr hneg
    have hne0 : ((bits &&& 0x8000000000000000#64) != 0#64) = false := by simp [hzero]
    have hxor_ge : ¬ ((bits ^^^ 0x8000000000000000#64).toNat < 2 ^ 63) := by
      rw [xor_sign64_toNat bits hneg]; omega
    have hxor_nz : ((bits ^^^ 0x8000000000000000#64) &&& 0x8000000000000000#64 != 0#64) = true := by
      simp only [bne_iff_ne, ne_eq]
      intro hc
      exact hxor_ge ((and_sign64_eq_zero_iff _).mp hc)
    simp only [hne0, Bool.false_eq_true, ↓reduceIte, hxor_nz]
    rw [BitVec.xor_assoc, BitVec.xor_self, BitVec.xor_zero]
  · have hnz : ((bits &&& 0x8000000000000000#64) != 0#64) = true := by
      simp only [bne_iff_ne, ne_eq]
      intro hc
      exact hneg ((and_sign64_eq_zero_iff _).mp hc)
    have hnot_lt : (~~~bits).toNat < 2 ^ 63 := by
      rw [not64_toNat]; omega
    have hnot_z : ((~~~bits) &&& 0x8000000000000000#64 != 0#64) = false := by
      simp [(and_sign64_eq_zero_iff _).mpr hnot_lt]
    simp only [hnz, ↓reduceIte, hnot_z, Bool.false_eq_true, BitVec.not_not]

theorem float32SortKey_roundTrip (bits : BitVec 32) (hne : bits ≠ 0x80000000#32) :
    sortKeyToFloat32Bits (float32BitsToSortKey bits) = bits := by
  unfold float32BitsToSortKey sortKeyToFloat32Bits
  have hbeq : (bits == 0x80000000#32) = false := beq_false_of_ne hne
  simp only [hbeq, Bool.false_eq_true, ↓reduceIte]
  by_cases hneg : bits.toNat < 2 ^ 31
  · have hzero : bits &&& 0x80000000#32 = 0#32 := (and_sign32_eq_zero_iff bits).mpr hneg
    have hne0 : ((bits &&& 0x80000000#32) != 0#32) = false := by simp [hzero]
    have hxor_ge : ¬ ((bits ^^^ 0x80000000#32).toNat < 2 ^ 31) := by
      rw [xor_sign32_toNat bits hneg]; omega
    have hxor_nz : ((bits ^^^ 0x80000000#32) &&& 0x80000000#32 != 0#32) = true := by
      simp only [bne_iff_ne, ne_eq]
      intro hc
      exact hxor_ge ((and_sign32_eq_zero_iff _).mp hc)
    simp only [hne0, Bool.false_eq_true, ↓reduceIte, hxor_nz]
    rw [BitVec.xor_assoc, BitVec.xor_self, BitVec.xor_zero]
  · have hnz : ((bits &&& 0x80000000#32) != 0#32) = true := by
      simp only [bne_iff_ne, ne_eq]
      intro hc
      exact hneg ((and_sign32_eq_zero_iff _).mp hc)
    have hnot_lt : (~~~bits).toNat < 2 ^ 31 := by
      rw [not32_toNat]; omega
    have hnot_z : ((~~~bits) &&& 0x80000000#32 != 0#32) = false := by
      simp [(and_sign32_eq_zero_iff _).mpr hnot_lt]
    simp only [hnz, ↓reduceIte, hnot_z, Bool.false_eq_true, BitVec.not_not]

/-- Exact IEEE-754 sign-magnitude ordering on binary64 bit patterns (treating `-0.0 = +0.0`).
    For finite non-NaN floats, `float64OrderedLt a b` coincides with IEEE-754 `a < b`. -/
def float64OrderedLt (a b : BitVec 64) : Prop :=
  let aNeg := 2 ^ 63 < a.toNat
  let bNeg := 2 ^ 63 < b.toNat
  let aMag := a.toNat % 2 ^ 63
  let bMag := b.toNat % 2 ^ 63
  (aNeg ∧ bNeg ∧ bMag < aMag) ∨ (aNeg ∧ ¬bNeg) ∨ (¬aNeg ∧ ¬bNeg ∧ aMag < bMag)

/-- Exact IEEE-754 sign-magnitude ordering on binary32 bit patterns (treating `-0.0 = +0.0`).
    For finite non-NaN floats, `float32OrderedLt a b` coincides with IEEE-754 `a < b`. -/
def float32OrderedLt (a b : BitVec 32) : Prop :=
  let aNeg := 2 ^ 31 < a.toNat
  let bNeg := 2 ^ 31 < b.toNat
  let aMag := a.toNat % 2 ^ 31
  let bMag := b.toNat % 2 ^ 31
  (aNeg ∧ bNeg ∧ bMag < aMag) ∨ (aNeg ∧ ¬bNeg) ∨ (¬aNeg ∧ ¬bNeg ∧ aMag < bMag)

private theorem float64SortKey_toNat (b : BitVec 64) :
    (float64BitsToSortKey b).toNat =
      if 2 ^ 63 < b.toNat then 2 ^ 64 - 1 - b.toNat
      else 2 ^ 63 + b.toNat % 2 ^ 63 := by
  unfold float64BitsToSortKey
  have hlt := b.isLt
  by_cases hz : b = 0x8000000000000000#64
  · subst hz; decide
  · have hbeq : (b == 0x8000000000000000#64) = false := beq_false_of_ne hz
    simp only [hbeq, Bool.false_eq_true, ↓reduceIte]
    by_cases hpos : b.toNat < 2 ^ 63
    · have hzero : b &&& 0x8000000000000000#64 = 0#64 := (and_sign64_eq_zero_iff b).mpr hpos
      have hne0 : ((b &&& 0x8000000000000000#64) != 0#64) = false := by simp [hzero]
      simp only [hne0, Bool.false_eq_true, ↓reduceIte]
      rw [xor_sign64_toNat b hpos]
      have hngt : ¬ (2 ^ 63 < b.toNat) := by omega
      simp only [hngt, ↓reduceIte]
      omega
    · have hgt : 2 ^ 63 < b.toNat := by
        have hneNat : b.toNat ≠ 2 ^ 63 := by
          intro heq
          apply hz
          apply BitVec.eq_of_toNat_eq
          simpa using heq
        omega
      have hnz : ((b &&& 0x8000000000000000#64) != 0#64) = true := by
        simp only [bne_iff_ne, ne_eq]
        intro hc
        exact hpos ((and_sign64_eq_zero_iff _).mp hc)
      simp only [hnz, ↓reduceIte, hgt, not64_toNat]

private theorem float32SortKey_toNat (b : BitVec 32) :
    (float32BitsToSortKey b).toNat =
      if 2 ^ 31 < b.toNat then 2 ^ 32 - 1 - b.toNat
      else 2 ^ 31 + b.toNat % 2 ^ 31 := by
  unfold float32BitsToSortKey
  have hlt := b.isLt
  by_cases hz : b = 0x80000000#32
  · subst hz; decide
  · have hbeq : (b == 0x80000000#32) = false := beq_false_of_ne hz
    simp only [hbeq, Bool.false_eq_true, ↓reduceIte]
    by_cases hpos : b.toNat < 2 ^ 31
    · have hzero : b &&& 0x80000000#32 = 0#32 := (and_sign32_eq_zero_iff b).mpr hpos
      have hne0 : ((b &&& 0x80000000#32) != 0#32) = false := by simp [hzero]
      simp only [hne0, Bool.false_eq_true, ↓reduceIte]
      rw [xor_sign32_toNat b hpos]
      have hngt : ¬ (2 ^ 31 < b.toNat) := by omega
      simp only [hngt, ↓reduceIte]
      omega
    · have hgt : 2 ^ 31 < b.toNat := by
        have hneNat : b.toNat ≠ 2 ^ 31 := by
          intro heq
          apply hz
          apply BitVec.eq_of_toNat_eq
          simpa using heq
        omega
      have hnz : ((b &&& 0x80000000#32) != 0#32) = true := by
        simp only [bne_iff_ne, ne_eq]
        intro hc
        exact hpos ((and_sign32_eq_zero_iff _).mp hc)
      simp only [hnz, ↓reduceIte, hgt, not32_toNat]

theorem float64SortKey_order_preserving (a b : BitVec 64) :
    float64OrderedLt a b ↔ float64BitsToSortKey a < float64BitsToSortKey b := by
  rw [BitVec.lt_def, float64SortKey_toNat a, float64SortKey_toNat b]
  unfold float64OrderedLt
  have ha := a.isLt
  have hb := b.isLt
  by_cases han : 2 ^ 63 < a.toNat <;> by_cases hbn : 2 ^ 63 < b.toNat <;> simp [han, hbn] <;> omega

theorem float32SortKey_order_preserving (a b : BitVec 32) :
    float32OrderedLt a b ↔ float32BitsToSortKey a < float32BitsToSortKey b := by
  rw [BitVec.lt_def, float32SortKey_toNat a, float32SortKey_toNat b]
  unfold float32OrderedLt
  have ha := a.isLt
  have hb := b.isLt
  by_cases han : 2 ^ 31 < a.toNat <;> by_cases hbn : 2 ^ 31 < b.toNat <;> simp [han, hbn] <;> omega

end Spur.Bitmath
