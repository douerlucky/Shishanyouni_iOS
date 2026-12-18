/// 登录密码加密使用的 RSA 公钥。两套服务分别维护自己的公钥。
enum PublicKeys
{
    static let school = """
    -----BEGIN PUBLIC KEY-----
    MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAnzp4yI0i0PYBYJ/v/0U9
    iTve0YrY+kAPaAtVRN0Ueo3M0flwev5B3BHaDd+Nmh+g7X/O4fkSQRWNiAy7PSFY
    KIzQPHgdqh4dHYeclBPf7bIWQMM0PLY6noETpPqDzczemKsFEjZ8hQy61tXF9E9K
    fjbNdGCbJshUsXq1c2rZNoFEN4vtV2A/WGXJX3OH7byh6hD0DODMw34ouSnnuk8b
    5P+Sho+nraZP2K4rJgMkkKmVQGyIfzlJ+ve+HoZXEs3rHxN2tWe1UCDeaa2UbgOD
    qXIwqkRqh0nWz1QiTW7yNuP6hBacGaupOUu0fYutPiiqHqm2AUuI5Qp7XbWyobLI
    PwIDAQAB
    -----END PUBLIC KEY-----
    """

    static let shishanyouni = """
    -----BEGIN PUBLIC KEY-----
    MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQC4juOc5iyP+n1xZCtEtT4lZNeZ
    9UsFMla+t/+wIEx62Kwej7fiMZq04XfeS9yJQ1yTIT+08xezGGOo06H9OeKXy4et
    WZ/tRqrSp8Qv/IOJO+RxgcarrZqdSKZaoygscePqWaZzWv0z26vkY43z5tdm7MSC
    CAwbgL5zteyGGD5gmQIDAQAB
    -----END PUBLIC KEY-----
    """
}
