# Animações aprovadas

O usuário aprovou o agachamento do Arthur na versão 1.88 em 4 de dezembro de 2026 e pediu que ele só seja alterado mediante novo pedido explícito. A aprovação abrange a pose parada, os apoios, a marcha e as transições. A versão aprovada está no [APK público 1.88](https://raw.githubusercontent.com/igorxs499-ops/Lost-Coust/apk-online-188/Lost-Coast-1.88-Online.apk). O arquivo Backup-Arthur-Agachamento-Aprovado-1.58.zip preserva a aprovação anterior.

Qualquer alteração em uma animação aprovada exige autorização explícita do usuário para aquela animação. A regra vale para todas as animações já aprovadas e também para as que forem aprovadas daqui em diante. Ela inclui clipes, rig, retargeting, parâmetros de movimento, blending, Foot IK e ajustes procedurais que mudem o resultado da animação aprovada. Antes de editar um sistema compartilhado, verifique se a mudança afeta alguma dessas animações. Se afetar, preserve o comportamento aprovado ou obtenha a autorização explícita do usuário antes de aplicar a mudança.

## Salto do Arthur na v1.60

`scripts/SaltoArthur.gd` sincroniza os eventos de `assets/personagem/SaltosArthur.res` com a física de `scripts/ArthurJogavel.gd`. A biblioteca contém tomadas de parada, caminhada e corrida. Atualmente os dois saltos em movimento usam a tomada de corrida ou sua versão espelhada, com física e postura próprias para a caminhada. Cada tomada contém a preparação, a impulsão, a fase aérea, a absorção e a retomada. Consulte `assets/personagem/Saltos-Creditos.txt` para rastrear as gravações e seus termos de uso.

Ao editar o salto, mantenha a ordem dos eventos `launch < apex < contact < absorption` e os intervalos `contacts_l` e `contacts_r` em segundos da tomada. A impulsão começa no quadro de saída da captura. O contato físico dispara a aterrissagem. Durante um salto, preserve o vetor horizontal de saída até o contato com o chão e ajuste a retomada à passada de saída da captura.

Verifique salto parado e em corrida, soltura do controle no ar, teto baixo, terreno inclinado e retorno à locomoção. O repouso, a caminhada, a corrida e o agachamento aprovados continuam sujeitos à regra de autorização explícita acima.

## Publicação no GitHub

A pedido do usuário, publique cada alteração do jogo no repositório [Lost-Coust](https://github.com/igorxs499-ops/Lost-Coust) depois de verificar a versão. Inclua as alterações do projeto Godot e mantenha as versões anteriores acessíveis. Preserve as animações aprovadas pelas regras acima.
