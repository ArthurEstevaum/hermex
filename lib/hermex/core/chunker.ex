defmodule Hermex.Core.Chunker do
  @moduledoc """
  Acumula bytes de áudio e emite blocos completos de `chunk_bytes`,
  preservando a sobra sem perder nem duplicar nada.

  O tail parcial nunca vira registro; quem usa o chunker decide o que fazer
  com a sobra ao parar (ver `flush/1`).
  """

  @enforce_keys [:chunk_bytes]
  defstruct chunk_bytes: nil, buffer: <<>>

  @type t :: %__MODULE__{chunk_bytes: pos_integer(), buffer: binary()}

  @spec new(pos_integer()) :: t()
  def new(chunk_bytes) when is_integer(chunk_bytes) and chunk_bytes > 0 do
    %__MODULE__{chunk_bytes: chunk_bytes, buffer: <<>>}
  end

  @doc "Empurra `data` para o buffer e devolve os blocos completos emitidos, em ordem."
  @spec push(t(), binary()) :: {t(), [binary()]}
  def push(%__MODULE__{} = chunker, data) when is_binary(data) do
    {chunks, rest} = split(chunker.buffer <> data, chunker.chunk_bytes, [])
    {%{chunker | buffer: rest}, chunks}
  end

  @doc "Devolve a sobra atual (menor que `chunk_bytes`) e zera o buffer."
  @spec flush(t()) :: {t(), binary()}
  def flush(%__MODULE__{} = chunker) do
    {%{chunker | buffer: <<>>}, chunker.buffer}
  end

  defp split(bin, size, acc) when byte_size(bin) >= size do
    <<chunk::binary-size(^size), rest::binary>> = bin
    split(rest, size, [chunk | acc])
  end

  defp split(bin, _size, acc), do: {Enum.reverse(acc), bin}
end
