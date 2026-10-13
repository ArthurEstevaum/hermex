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

  @doc """
  Verdadeiro quando nenhuma checagem acusou adulteração.

  Deliberadamente **não** se chama `valid?`: não é um veredito sobre a
  sessão, é só "nada apontou problema". A diferença importa porque
  `:unsealed` não conta como achado — uma sessão sem selo é um estado
  legítimo (um crash no meio da gravação), reportado honestamente como
  tal, e não uma acusação. Quem precisa do veredito lê os status um por
  um; isto existe só para os lugares que precisam decidir sim/não, e
  precisam decidir igual (a demonstração de ataques e a exportação).
  """
  @spec no_findings?(t()) :: boolean()
  def no_findings?(%__MODULE__{} = report) do
    report.header_valid? != false and
      Enum.all?(report.blocks, fn {_index, status} -> status == :ok end) and
      report.session_status not in [:seal_mismatch, :truncated]
  end
end
