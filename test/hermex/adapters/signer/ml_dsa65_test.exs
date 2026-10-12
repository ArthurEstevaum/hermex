defmodule Hermex.Adapters.Signer.MlDsa65Test do
  use ExUnit.Case, async: true
  use ExUnitProperties
  @moduletag :tmp_dir

  alias Hermex.Adapters.Signer.MlDsa65

  test "alg_id" do
    assert MlDsa65.alg_id() == "mldsa65"
  end

  test "gera uma chave pública de 1952 bytes e persiste em arquivo", %{tmp_dir: tmp} do
    path = Path.join(tmp, "key")
    refute File.exists?(path)

    {public, _private} = MlDsa65.load_or_generate(path)

    assert byte_size(public) == 1952
    assert File.exists?(path)
  end

  test "carregar duas vezes devolve a mesma chave", %{tmp_dir: tmp} do
    path = Path.join(tmp, "key")

    key1 = MlDsa65.load_or_generate(path)
    key2 = MlDsa65.load_or_generate(path)

    assert key1 == key2
  end

  property "sign/verify: toda mensagem assinada verifica contra a chave pública", %{tmp_dir: tmp} do
    key = MlDsa65.load_or_generate(Path.join(tmp, "key"))
    public = MlDsa65.public_key(key)

    check all(message <- StreamData.binary(max_length: 200)) do
      signature = MlDsa65.sign(key, message)
      assert byte_size(signature) == 3309
      assert MlDsa65.verify(public, message, signature)
    end
  end

  property "verify rejeita mensagem diferente da assinada", %{tmp_dir: tmp} do
    key = MlDsa65.load_or_generate(Path.join(tmp, "key"))
    public = MlDsa65.public_key(key)

    check all(
            message <- StreamData.binary(max_length: 200),
            tampered <- StreamData.binary(max_length: 200),
            message != tampered
          ) do
      signature = MlDsa65.sign(key, message)
      refute MlDsa65.verify(public, tampered, signature)
    end
  end

  test "verify rejeita assinatura de outra chave", %{tmp_dir: tmp} do
    key_a = MlDsa65.load_or_generate(Path.join(tmp, "a"))
    key_b = MlDsa65.load_or_generate(Path.join(tmp, "b"))
    message = "mensagem"

    signature_from_b = MlDsa65.sign(key_b, message)

    refute MlDsa65.verify(MlDsa65.public_key(key_a), message, signature_from_b)
  end
end
