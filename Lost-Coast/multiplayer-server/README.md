# Lost Coast — servidor multiplayer

O modo **Jogar online** abre uma sala privada de dois jogadores na Enseada. Cada pessoa controla um Arthur no próprio celular. O servidor administra as salas e retransmite posição, direção e pose do personagem. A simulação do personagem roda no aparelho de cada jogador. As salas existem em memória e encerram quando todos saem ou o servidor reinicia.

## Executar

Com Node.js 22 ou mais recente, execute nesta pasta:

```sh
npm ci --omit=dev
npm start
```

O servidor aceita WebSocket em `/jogo` e responde a `GET /health`. A porta padrão é 3000. A variável `PORT` permite usar outra porta.

Para teste no próprio computador, configure `multiplayer/server_url` como `ws://127.0.0.1:3000/jogo` no `project.godot`. Para pessoas em redes diferentes, rode a mesma aplicação em uma hospedagem com endereço público e suporte a WebSocket. Use uma instância e deixe a hospedagem terminar o TLS, ou coloque um proxy HTTPS na frente do servidor. Em uma VPS com Caddy e o domínio apontado para ela, a configuração do proxy fica assim:

```caddyfile
jogo.seudominio.com {
    reverse_proxy 127.0.0.1:3000
}
```

No Docker, a imagem usa o mesmo servidor:

```sh
docker build -t lost-coast-multiplayer .
docker run --rm -p 127.0.0.1:3000:3000 lost-coast-multiplayer
```

Configure o endereço público em `multiplayer/server_url` antes de exportar. Nos dois celulares, abra **Jogar online**. Um jogador toca em **Criar** e compartilha o código de seis caracteres que aparece na Enseada. O outro digita o código e toca em **Entrar**. Os celulares se conectam ao servidor e podem usar redes diferentes.

O APK de teste ARM64 usa o pacote `org.linhademare.resgate.corridacm.arthuronline` e instala em paralelo com a versão 1.60. Requer a permissão de internet, incluída na exportação Android.

## Render gratuito

O `render.yaml` da raiz define um Web Service **Free** com Node.js. Para implantação manual no painel do Render, selecione o repositório com esses arquivos, configure `multiplayer-server` como Root Directory, `npm ci --omit=dev` como Build Command, `npm start` como Start Command e `/health` como Health Check Path. Selecione o plano Free.

O endereço configurado no projeto fica no formato `wss://<nome-do-serviço>.onrender.com/jogo`. A primeira conexão após um período sem jogadores pode demorar enquanto o serviço inicia.
