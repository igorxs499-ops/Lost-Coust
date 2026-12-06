# Assinatura Android do Lost Coast

O arquivo [lost-coast-signing-cert.pem](lost-coast-signing-cert.pem) contém o certificado público extraído do APK 2.07, revisão 120, distribuído pelo site. Ele serve para conferir quem assinou um APK.

Fingerprint SHA-256 do certificado:

```text
525dbe7d19a088f91db53f9cab74198f4790355796bf8cc7fe12292cf4e68b0b
```

Para conferir a assinatura de um APK, execute o `apksigner` do Android SDK:

```sh
apksigner verify --print-certs Lost-Coast.apk
```

Para que o Android aceite uma atualização por cima da revisão 120, mantenha o pacote `org.linhademare.resgate.corridacm.arthuronline.mergulho` e assine o APK com a chave original. Guarde uma cópia da keystore e a senha em armazenamento privado. No GitHub Actions, use segredos do repositório para fornecer a keystore e a senha ao fluxo que assina o APK.
