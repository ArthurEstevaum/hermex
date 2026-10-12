defmodule Hermex.Adapters.Signer.KeyFile do
  @moduledoc """
  Persistência comum de um par de chave (pública, privada) em arquivo,
  compartilhada pelos adapters de assinatura baseados em arquivo local
  (`Ed25519File`, `MlDsa65`).
  """

  @doc "Carrega o par de `path`, ou gera um novo com `generate` e grava nele."
  @spec load_or_generate(Path.t(), (-> {binary(), binary()})) :: {binary(), binary()}
  def load_or_generate(path, generate) when is_function(generate, 0) do
    case File.read(path) do
      {:ok, contents} -> decode(contents)
      {:error, :enoent} -> generate_and_save(path, generate)
    end
  end

  defp generate_and_save(path, generate) do
    {public, private} = generate.()
    File.write!(path, encode(public, private))
    {public, private}
  end

  defp encode(public, private) do
    Base.encode64(public) <> "\n" <> Base.encode64(private) <> "\n"
  end

  defp decode(contents) do
    [pub_b64, priv_b64 | _] = String.split(contents, "\n", trim: true)
    {Base.decode64!(pub_b64), Base.decode64!(priv_b64)}
  end
end
