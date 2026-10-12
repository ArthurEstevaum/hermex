defmodule Hermex.Core.Report do
  @moduledoc """
  Resultado de uma verificação. Nunca um booleano — ver CLAUDE.md.

  `header_valid?` e `session_status` são `nil` quando a verificação é de
  um trecho recortado (`Verifier.verify_clip/5`), que não tem cabeçalho
  nem selo para checar.
  """

  @type block_status ::
          :ok
          | :bad_signature
          | :audio_mismatch
          | :broken_link
          | :wrong_session
          | :out_of_order

  @type session_status :: :sealed | :unsealed | :seal_mismatch | :truncated

  @type block_report :: {index :: non_neg_integer(), block_status()}

  @enforce_keys [:header_valid?, :blocks, :session_status]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          header_valid?: boolean() | nil,
          blocks: [block_report()],
          session_status: session_status() | nil
        }
end
