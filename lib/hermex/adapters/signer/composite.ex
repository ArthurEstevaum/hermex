defmodule Hermex.Adapters.Signer.Composite do
  @moduledoc """
  Assinatura híbrida: Ed25519 (clássica) + ML-DSA-65 (pós-quântica), ambas
  exigidas. Um atacante só forja se quebrar as duas ao mesmo tempo —
  Ed25519 por criptoanálise clássica ou um computador quântico futuro,
  ML-DSA por uma falha ainda não descoberta no esquema novo.

  Chave pública e assinatura são a concatenação dos dois componentes,
  cada um com prefixo de tamanho (`Encoding.var16/1`) para que `verify/3`
  saiba onde um termina e o outro começa.
  """

  @behaviour Hermex.Ports.Signer

  alias Hermex.Adapters.Signer.{Ed25519File, MlDsa65}
  alias Hermex.Core.Encoding

  @type key :: {Ed25519File.key(), MlDsa65.key()}

  @impl true
  def alg_id, do: "ed25519+mldsa65"

  @doc "Carrega (ou gera) o par Ed25519 e o par ML-DSA-65, cada um no seu arquivo."
  @spec load_or_generate(Path.t(), Path.t()) :: key()
  def load_or_generate(ed25519_path, mldsa_path) do
    {Ed25519File.load_or_generate(ed25519_path), MlDsa65.load_or_generate(mldsa_path)}
  end

  @impl true
  def public_key({ed25519_key, mldsa_key}) do
    Encoding.var16(Ed25519File.public_key(ed25519_key)) <>
      Encoding.var16(MlDsa65.public_key(mldsa_key))
  end

  @impl true
  def sign({ed25519_key, mldsa_key}, message) do
    Encoding.var16(Ed25519File.sign(ed25519_key, message)) <>
      Encoding.var16(MlDsa65.sign(mldsa_key, message))
  end

  @impl true
  def verify(public_key, message, signature) do
    with {:ok, ed_pub, rest} <- Encoding.take_var16(public_key),
         {:ok, mldsa_pub, <<>>} <- Encoding.take_var16(rest),
         {:ok, ed_sig, rest} <- Encoding.take_var16(signature),
         {:ok, mldsa_sig, <<>>} <- Encoding.take_var16(rest) do
      Ed25519File.verify(ed_pub, message, ed_sig) and
        MlDsa65.verify(mldsa_pub, message, mldsa_sig)
    else
      _ -> false
    end
  end
end
