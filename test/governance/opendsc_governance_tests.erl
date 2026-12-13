-module(opendsc_governance_tests).
-include_lib("eunit/include/eunit.hrl").

governance_policies_test_() ->
    {timeout, 30, fun governance_policies/0}.

governance_policies() ->
    {ok, [{application, opendsc, AppProperties}]} =
        file:consult(opendsc_config_test_support:application_manifest(".")),
    ?assertEqual(["Apache-2.0"], proplists:get_value(licenses, AppProperties)),
    assert_contains("LICENSE", <<"Apache License">>),
    assert_contains("LICENSE", <<"Version 2.0">>),
    lists:foreach(
        fun(Number) ->
            assert_contains("LICENSE", list_to_binary(["   ", integer_to_list(Number), ". "]))
        end,
        lists:seq(1, 9)
    ),
    assert_contains("LICENSE", <<"END OF TERMS AND CONDITIONS">>),
    assert_contains("README.md", <<"](LICENSE)">>),
    assert_contains("README.md", <<"](CONTRIBUTING.md)">>),
    assert_contains("README.md", <<"[Code of Conduct](CODE_OF_CONDUCT.md)">>),
    assert_contains("README.md", <<"](SECURITY.md)">>),
    assert_contains("README.md", <<"[Changelog](CHANGELOG.md)">>),
    assert_contains("CONTRIBUTING.md", <<"DCO 1.1">>),
    assert_contains("CONTRIBUTING.md", <<"Signed-off-by:">>),
    assert_contains("CONTRIBUTING.md", <<"manual review">>),
    assert_contains("CONTRIBUTING.md", <<"no automated blocking sign-off">>),
    assert_contains("CONTRIBUTING.md", <<"no Contributor License Agreement (CLA)">>),
    assert_contains("CONTRIBUTING.md", <<"no independent approval is">>),
    assert_contains("CONTRIBUTING.md", <<"one maintainer approval is required">>),
    assert_contains("CONTRIBUTING.md", <<"All merge methods">>),
    assert_contains("CONTRIBUTING.md", <<"current with its base">>),
    assert_contains("CONTRIBUTING.md", <<"docs/development">>),
    assert_contains("CODE_OF_CONDUCT.md", <<"Contributor Covenant">>),
    assert_contains("CODE_OF_CONDUCT.md", <<"version 2.1">>),
    assert_contains("CODE_OF_CONDUCT.md", <<"stefano.bertuola@gmail.com">>),
    assert_contains("CODE_OF_CONDUCT.md", <<"privacy and security">>),
    assert_contains("SECURITY.md", <<"security/advisories/new">>),
    assert_contains("SECURITY.md", <<"latest 0.x minor">>),
    assert_contains("SECURITY.md", <<"7 days">>),
    assert_contains("SECURITY.md", <<"30 days">>),
    assert_contains("SECURITY.md", <<"coordinate disclosure">>),
    assert_contains("SECURITY.md", <<"guaranteed service-level agreement">>),
    assert_contains("CHANGELOG.md", <<"Keep a Changelog">>),
    assert_contains("CHANGELOG.md", <<"## [Unreleased]">>),
    assert_contains("CHANGELOG.md", <<"F1">>),
    assert_contains("CHANGELOG.md", <<"F2">>),
    assert_contains("CHANGELOG.md", <<"v0.1.0">>),
    assert_contains("CHANGELOG.md", <<"minor version">>).

assert_contains(Path, Expected) ->
    {ok, Contents} = file:read_file(Path),
    ?assertNotEqual(nomatch, binary:match(Contents, Expected)).
