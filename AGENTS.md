# Lost Coast — contexto para Codex

Este repositório pertence ao projeto Lost Coast de Igor XS. O agachamento aprovado está na versão **1.88**. O usuário exige autorização explícita para qualquer alteração nesse agachamento, incluindo a pose, a marcha, os apoios e as transições. Os arquivos abaixo registram a distribuição histórica da versão 1.60.

## Arquivos da versão

- [Projeto Godot completo](https://github.com/igorxs499-ops/Lost-Coust/raw/37f97951f4780dd3db2a7b3aa0459b39b0c9aabe/Lost-Coast-Arthur-1.60-Godot.zip)
- [APK Android ARM64 assinado](https://github.com/igorxs499-ops/Lost-Coust/raw/37f97951f4780dd3db2a7b3aa0459b39b0c9aabe/Lost-Coast-Arthur-1.60-ARM64.apk)
- [Página da versão](https://github.com/igorxs499-ops/Lost-Coust/releases/tag/v1.60)

Extraia o ZIP **Projeto Godot** e abra `Lost-Coast/project.godot` no Godot. O arquivo automático **Source code (zip)** do GitHub reúne os arquivos deste repositório de distribuição.

O APK ARM64 da v1.60 instala em paralelo com a v1.59. Ele usa a assinatura de distribuição desta edição e o pacote `org.linhademare.resgate.corridacm.arthur160`. O Android mantém os dados de cada instalação separados.

- SHA-256 do projeto `208f697a2779c8efd53e5d14b5c83e17d018ae80c5c8fd990c46a8b9b53d1100`
- SHA-256 do APK `1e5c5eceafae473e286438c13bbfbeff8f419c1ce662700a71629496ee073b4e`

## Restrições do projeto

Leia `Lost-Coast/AGENTS.md` depois da extração. Preserve as animações aprovadas do Arthur, incluindo repouso, caminhada, corrida e agachamento. Qualquer alteração exige autorização explícita do usuário para a animação afetada. A regra abrange o resultado de clipes, rig, retargeting, blending, movimento e Foot IK.

A v1.60 usa a biblioteca `SaltosArthur.res` com as capturas humanas CMU 16_03, 133_03 e 127_28 para o salto parado, de caminhada e de corrida. Os créditos, os termos de uso e as tomadas estão em `Lost-Coast/assets/personagem/Saltos-Creditos.txt`. O controlador marca a impulsão pela captura e o impacto pelo contato físico com o chão.

## Publicação no GitHub

A pedido do usuário, publique cada alteração do jogo no repositório [Lost-Coust](https://github.com/igorxs499-ops/Lost-Coust) depois de verificar a versão. Inclua as alterações do projeto Godot e mantenha as versões anteriores acessíveis. Preserve as animações aprovadas pelas regras acima.

Ao publicar um APK novo para os jogadores, mantenha o nome de exibição **Lost Coast**. O site de instalação distribui o APK pelo armazenamento próprio em `/apk` e lê os dados de `/latest-release.json`. Publique o APK assinado e os metadados pelo endpoint autenticado do site, confira o SHA-256 do download público e registre a versão na branch `apk-online-207-refinamento`. Em `changes`, liste `fixes` (correções), `additions` (adições) e `adjustments` (ajustes). Não exponha links para o repositório no site.

O APK Android principal de distribuição deve incluir apenas `arm64-v8a` para manter o tamanho próximo de 54 MB. Caso seja necessária compatibilidade com ARMv7, gere um APK separado. Incremente `version/code` em cada publicação, mantenha o pacote `org.linhademare.resgate.corridacm.arthuronline.mergulho` e assine com o mesmo certificado das revisões anteriores. O preset versionado gera APK sem assinatura; configure o modelo de exportação e a chave fora do repositório. Antes de publicar, confira arquiteturas, alinhamento, assinatura e hash do arquivo baixado pelo site.
