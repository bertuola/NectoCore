defmodule OpenDSC.Management.TestCertificates do
  import ExUnit.Callbacks, only: [on_exit: 1]
  @curve {:namedCurve, {1, 2, 840, 10_045, 3, 1, 7}}

  def certificate(directory, name, root, from, to, key \\ @curve) do
    data =
      :public_key.pkix_test_data(%{
        root: root,
        peer: [
          key: key,
          digest: :sha256,
          validity: {Date.to_erl(from), Date.to_erl(to)},
          extensions: [
            {:Extension, {2, 5, 29, 15}, false, [:digitalSignature, :keyAgreement]},
            {:Extension, {2, 5, 29, 17}, false, [{:dNSName, ~c"localhost"}]}
          ]
        ]
      })

    {key_type, key_der} = data[:key]
    certfile = Path.join(directory, name <> ".pem")
    keyfile = Path.join(directory, name <> ".key")
    File.write!(certfile, :public_key.pem_encode([{:Certificate, data[:cert], :not_encrypted}]))
    File.write!(keyfile, :public_key.pem_encode([{key_type, key_der, :not_encrypted}]))
    File.chmod!(keyfile, 0o600)

    on_exit(fn ->
      File.rm!(certfile)
      File.rm!(keyfile)
    end)

    [certfile: certfile, keyfile: keyfile]
  end
end
