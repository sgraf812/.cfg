---
name: symm
description: Rules for Lean metaprogramming in `SymM` and monads derived from it (`VCGenM`, `vcgen`, `mvcgen`, `sym`, `distill`). Read before you write or change tactic code that builds goals, targets or proof terms in `SymM`.
---

# `SymM` code

**No `Meta` term-builders in `SymM`.** In `SymM` and monads derived from it
(vcgen's `VCGenM`, mvcgen, sym), never build goal, target or proposition terms
with `Meta.mkAppM`, `Meta.mkApp*`, `mkConst`, `Meta.synthInstance`, `mkAppN`,
`Meta.mkLambdaFVars`, etc. Unshared proof terms (the proof of a simp step, a
proof argument) may be built with raw `mkApp`/`mkConst`/`mkLambda`.
Use the SymM builders: `mkAppNS`, `mkConstS`, `betaS`, `instantiateMVarsS`,
`isDefEqS`, `Sym.inferType`, `shareCommon`. Reconstruct an instance or subterm
from an existing subterm (of the `WPApp`, `op`, the goal entailment, or
otherwise) rather than synthesizing it; `synthInstance` need not return the
canonicalized instance the pipeline shares, silently breaking unification and
sharing downstream. If a feature genuinely cannot be done with the SymM API,
stop and ask for permission before falling back to a `Meta` function.
