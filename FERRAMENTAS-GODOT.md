# Ferramentas de desenvolvimento do Lost Coast

Abra `Lost-Coast/project.godot` com o Godot 4.7.2. As duas extensões vêm no repositório e funcionam sem conta ou assinatura. Os comandos abaixo partem da pasta `Lost-Coast`.

## Testes com GUT 9.7.1

O painel **GUT** fica na parte inferior do editor. A suíte inicial verifica entrada na natação, histerese e recuperação do apoio dos pés na saída da água.

```sh
godot --headless --editor --import --quit
godot --headless -s addons/gut/gut_cmdln.gd -gexit
```

A versão corresponde ao commit `aeb5d4f3f7f0a6c9b5e178876d6c99b791fda605`. A licença acompanha `addons/gut`. [Código-fonte e versão](https://github.com/bitwes/Gut/releases/tag/v9.7.1)

## Desempenho da Enseada com Profily 1.0.3

```sh
godot --script res://tools/dev/perfil_enseada.gd
```

A cena abre em modo de exploração. O painel mostra FPS, tempo de quadro, contagem de chamadas de desenho, quantidade de objetos e memória. **Ctrl+H** mostra ou esconde o painel. Use a mesma resolução, posição da câmera e trecho de jogo quando comparar medições. O comando carrega o Profily apenas nessa sessão de desenvolvimento e o preset Android exclui os arquivos dos plugins e dos testes.

A versão corresponde ao commit `c163a1f0f4198737c133d43a7c1b34baa129dad1`. A licença acompanha `addons/profily`. [Código-fonte](https://github.com/nodlag/profily/tree/c163a1f0f4198737c133d43a7c1b34baa129dad1)

## Captura no Android com Perfetto

Com o Android Platform Tools instalado e um aparelho Android 10 ou mais recente autorizado via ADB, abra o jogo e execute o comando. Durante os 15 segundos de captura, repita a situação que apresenta travamentos. O arquivo fica em uma pasta local própria. Abra-o no visualizador do Perfetto para consultar a linha do tempo de CPU e renderização.

```sh
adb devices -l
bash tools/dev/capturar_android.sh .
```

[Documentação do Android](https://developer.android.com/tools/perfetto) · [Visualizador Perfetto](https://ui.perfetto.dev/)
