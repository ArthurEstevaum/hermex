defmodule Hermex.Adapters.Signer.CompositeTest do
  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Hermex.Adapters.Signer.{Composite, Ed25519File, MlDsa65}

  test "alg_id" do
    assert Composite.alg_id() == "ed25519+mldsa65"
  end

  test "public_key concatena as duas chaves com prefixo de tamanho", %{tmp_dir: tmp} do
    key = load(tmp)
    {ed25519_key, mldsa_key} = key

    assert Composite.public_key(key) ==
             var16(Ed25519File.public_key(ed25519_key)) <> var16(MlDsa65.public_key(mldsa_key))
  end

  test "sign/verify: mensagem assinada verifica", %{tmp_dir: tmp} do
    key = load(tmp)
    public = Composite.public_key(key)
    signature = Composite.sign(key, "mensagem")

    assert Composite.verify(public, "mensagem", signature)
  end

  test "verify rejeita mensagem diferente da assinada", %{tmp_dir: tmp} do
    key = load(tmp)
    public = Composite.public_key(key)
    signature = Composite.sign(key, "mensagem")

    refute Composite.verify(public, "outra mensagem", signature)
  end

  test "verify rejeita se só a parte Ed25519 da assinatura for válida", %{tmp_dir: tmp} do
    {ed25519_key, mldsa_key} = load(tmp)
    public = Composite.public_key({ed25519_key, mldsa_key})
    message = "mensagem"

    forged_signature =
      var16(Ed25519File.sign(ed25519_key, message)) <> var16(garbage_mldsa_signature())

    refute Composite.verify(public, message, forged_signature)
  end

  test "verify rejeita se só a parte ML-DSA da assinatura for válida", %{tmp_dir: tmp} do
    {ed25519_key, mldsa_key} = load(tmp)
    public = Composite.public_key({ed25519_key, mldsa_key})
    message = "mensagem"

    forged_signature =
      var16(garbage_ed25519_signature()) <> var16(MlDsa65.sign(mldsa_key, message))

    refute Composite.verify(public, message, forged_signature)
  end

  test "verify rejeita bytes malformados sem lançar exceção" do
    refute Composite.verify(<<1, 2, 3>>, "mensagem", <<4, 5, 6>>)
  end

  defp load(tmp) do
    Composite.load_or_generate(Path.join(tmp, "ed25519.key"), Path.join(tmp, "mldsa65.key"))
  end

  defp garbage_ed25519_signature, do: :crypto.strong_rand_bytes(64)
  defp garbage_mldsa_signature, do: :crypto.strong_rand_bytes(3309)

  defp var16(bin), do: <<byte_size(bin)::big-unsigned-integer-size(16)>> <> bin
end
