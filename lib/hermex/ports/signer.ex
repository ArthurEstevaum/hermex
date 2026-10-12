defmodule Hermex.Ports.Signer do
  @moduledoc """
  Efeito de assinatura e verificação de uma mensagem.

  Hoje toda implementação (Ed25519, ML-DSA, a combinação das duas) é pura e
  determinística — poderia morar no core. Fica atrás deste port porque, na
  Fase 3, a implementação muda para uma chamada de hardware (TPM/StrongBox):
  o critério para existir como port não é só pureza, é "isso vai variar?"
  (ver CLAUDE.md).

  Geração e persistência de chave **não** fazem parte deste contrato: cada
  adapter tem seu próprio ciclo de vida de chave (arquivo, TPM, nenhuma
  chave no caso do `Unsigned`), exposto por funções próprias fora do
  behaviour. O que precisa ser uniforme para o resto do sistema é só
  `sign/2` e `verify/3`.
  """

  @typedoc "Material de chave, opaco e específico de cada adapter."
  @type key :: term()

  @doc "Identificador do algoritmo, gravado no cabeçalho de sessão contra downgrade."
  @callback alg_id() :: binary()

  @doc "Chave pública correspondente, nos bytes exatos gravados no cabeçalho."
  @callback public_key(key()) :: binary()

  @doc "Assina `message` com `key`."
  @callback sign(key(), message :: binary()) :: signature :: binary()

  @doc "Verifica `signature` de `message` contra `public_key`."
  @callback verify(public_key :: binary(), message :: binary(), signature :: binary()) ::
              boolean()
end
