//// Regression tests for the protocol-params reference-input scan.
////
//// `get_protocol_params_ref` locates the protocol-params UTxO by walking
//// `reference_inputs` and calling `assets.peek_first` on EACH one until a
//// policy id matches `protocol_params_cs`. `peek_first` is
////
////     list.head(list.tail(from_value(self.value))).1st
////
//// which — as its own doc comment states — "fails loudly if the output holds
//// no tokens (beyond Ada)": for an Ada-only value `from_value` yields a single
//// entry, `list.tail` yields `[]`, and `list.head([])` aborts the script.
////
//// A reference-script UTxO is exactly such an output: it holds only Ada
//// (min-Ada, sized up for the script bytes — often tens of Ada) plus a
//// `reference_script`, and NO tokens. It is also the canonical way a script is
//// supplied to a transaction (CIP-33): via `reference_inputs`. The ledger
//// orders `reference_inputs` canonically by `OutputReference`, which the
//// validator cannot control (and which can be forced by choosing where a
//// reference script is deployed).
////
//// So if any Ada-only reference-script input is ordered BEFORE the
//// protocol-params NFT input, the scan calls `peek_first` on it and aborts —
//// bricking every programmable-token transaction that supplies a script by
//// reference.
////
//// `params_scan_bricks_on_adaonly_refscript_input` is the reproduction: a
//// valid params lookup that SHOULD succeed but currently aborts (red until the
//// scan is made total over token-less reference inputs).
//// `params_scan_ok_when_params_input_first` isolates the cause — the very same
//// inputs succeed when the params NFT is reached first, proving the
//// transaction is otherwise well-formed and the brick is purely `peek_first`'s
//// partiality under reference-input ordering.

use cardano/address
use cardano/transaction.{Input, NoDatum, Output, OutputReference}
use programmable_logic/fixture
use programmable_logic/params.{
  registry_node_cs_field, with_protocol_params_fields,
}

/// A reference-script UTxO as normally deployed on-chain: Ada only (no tokens)
/// carrying a `reference_script`.
fn ada_only_reference_script_input() -> Input {
  Input {
    output_reference: OutputReference {
      transaction_id: #"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      output_index: 0,
    },
    output: Output {
      address: address.from_script(
        #"0000000000000000000000000000000000000000000000000000ffff",
      ),
      // Ada only, no tokens. (Real ref-script UTxOs hold more Ada than this to
      // satisfy min-Ada for the script bytes; the token count — zero — is what
      // triggers the bug, not the lovelace amount.)
      value: fixture.min_ada_value,
      datum: NoDatum,
      reference_script: Some(
        #"0000000000000000000000000000000000000000000000000000ffff",
      ),
    },
  }
}

/// The protocol-params NFT reference input (holds the params datum + NFT).
fn params_ref_input() -> Input {
  fixture.some_reference_input_protocol_params(
    fixture.protocol_params,
    "protocol params",
  )
}

// An Ada-only reference-script input ordered BEFORE the params NFT bricks the
// lookup. This SHOULD pass — the params UTxO is present and `registry_node_cs`
// is retrievable — but `peek_first` aborts on the token-less input first. Red
// against current code; goes green once the scan tolerates token-less
// reference inputs (e.g. a `has_currency_symbol` membership scan, as
// `registry_spend.ak` already does).
test params_scan_bricks_on_adaonly_refscript_input() {
  let ref_inputs = [ada_only_reference_script_input(), params_ref_input()]
  let fields <- with_protocol_params_fields(
    ref_inputs,
    fixture.policy_protocol_params,
  )
  registry_node_cs_field(fields) == fixture.policy_tokens_registry
}

// Control: the SAME two inputs, params NFT reached first. The scan matches on
// the first element and never calls `peek_first` on the Ada-only input, so the
// lookup succeeds — proving the transaction is well-formed and the brick above
// is purely `peek_first`'s partiality under reference-input ordering.
test params_scan_ok_when_params_input_first() {
  let ref_inputs = [params_ref_input(), ada_only_reference_script_input()]
  let fields <- with_protocol_params_fields(
    ref_inputs,
    fixture.policy_protocol_params,
  )
  registry_node_cs_field(fields) == fixture.policy_tokens_registry
}
