defmodule Hermex.Adapters.Signer.Ed25519FileTest do
  use ExUnit.Case, async: true
  use ExUnitProperties
  @moduletag :tmp_dir

  alias Hermex.Adapters.Signer.Ed25519File

  test "alg_id" do
    assert Ed25519File.alg_id() == "ed25519"
  end

  test "gera uma chave de 32 bytes e persiste em arquivo", %{tmp_dir: tmp} do
    path = Path.join(tmp, "key")
    refute File.exists?(path)

    {public, _private} = Ed25519File.load_or_generate(path)

    assert byte_size(public) == 32
    assert File.exists?(path)
  end

  test "carregar duas vezes devolve a mesma chave", %{tmp_dir: tmp} do
    path = Path.join(tmp, "key")

    key1 = Ed25519File.load_or_generate(path)
    key2 = Ed25519File.load_or_generate(path)

    assert key1 == key2
  end

  property "sign/verify: toda mensagem assinada verifica contra a chave pública", %{tmp_dir: tmp} do
    key = Ed25519File.load_or_generate(Path.join(tmp, "key"))
    public = Ed25519File.public_key(key)

    check all(message <- StreamData.binary()) do
      signature = Ed25519File.sign(key, message)
      assert Ed25519File.verify(public, message, signature)
    end
  end

  property "verify rejeita mensagem diferente da assinada", %{tmp_dir: tmp} do
    key = Ed25519File.load_or_generate(Path.join(tmp, "key"))
    public = Ed25519File.public_key(key)

    check all(
            message <- StreamData.binary(),
            tampered <- StreamData.binary(),
            message != tampered
          ) do
      signature = Ed25519File.sign(key, message)
      refute Ed25519File.verify(public, tampered, signature)
    end
  end

  test "verify rejeita assinatura de outra chave", %{tmp_dir: tmp} do
    key_a = Ed25519File.load_or_generate(Path.join(tmp, "a"))
    key_b = Ed25519File.load_or_generate(Path.join(tmp, "b"))
    message = "mensagem"

    signature_from_b = Ed25519File.sign(key_b, message)

    refute Ed25519File.verify(Ed25519File.public_key(key_a), message, signature_from_b)
  end
end
