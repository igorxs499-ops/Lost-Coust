# Animações aprovadas

O usuário aprovou explicitamente o agachamento do Arthur na versão 1.58. A aprovação abrange o repouso agachado, a marcha agachada, as transições e o resultado em jogo. O arquivo Backup-Arthur-Agachamento-Aprovado-1.58.zip guarda o projeto Godot original, o APK assinado e o vídeo de referência.

Qualquer alteração em uma animação aprovada exige autorização explícita do usuário para aquela animação. A regra vale para todas as animações já aprovadas e também para as que forem aprovadas daqui em diante. Ela inclui clipes, rig, retargeting, parâmetros de movimento, blending, Foot IK e ajustes procedurais que mudem o resultado da animação aprovada. Antes de editar um sistema compartilhado, verifique se a mudança afeta alguma dessas animações. Se afetar, preserve o comportamento aprovado ou obtenha a autorização explícita do usuário antes de aplicar a mudança.

## Salto do Arthur na v1.60

`scripts/SaltoArthur.gd` sincroniza os eventos de `assets/personagem/SaltosArthur.res` com a física de `scripts/ArthurJogavel.gd`. A biblioteca separa salto parado, de caminhada e de corrida. Cada tomada contém a preparação, a impulsão, a fase aérea, a absorção e a retomada. Consulte `assets/personagem/Saltos-Creditos.txt` para rastrear as gravações e seus termos de uso.

Ao editar o salto, mantenha a ordem dos eventos `launch < apex < contact < absorption` e os intervalos `contacts_l` e `contacts_r` em segundos da tomada. A impulsão começa no quadro de saída da captura. O contato físico dispara a aterrissagem. Durante um salto, preserve o vetor horizontal de saída até o contato com o chão e ajuste a retomada à passada de saída da captura.

Verifique salto parado e em corrida, soltura do controle no ar, teto baixo, terreno inclinado e retorno à locomoção. As animações aprovadas continuam sujeitas à regra de autorização explícita acima.

## Agachamento em teste na v1.61

O usuário autorizou ajustar as transições das mãos e a profundidade do repouso agachado. A v1.61 é uma compilação de teste para avaliação. O agachamento anteriormente aprovado permanece documentado acima.

O repouso baixa a pelve e o tronco e passa o apoio entre as duas mãos. `scripts/FurtividadeArthur.gd` conduz a mistura ao parar, ao retomar a marcha e ao levantar. `scripts/ApoioDasMaos.gd` ajusta o braço ao apoio medido na superfície, após a correção dos pés. A marcha agachada usa a velocidade e a postura em movimento da v1.60. Ao testar, confira o apoio alternado, a saída para a marcha, o retorno ao repouso e a reversão do botão durante a transição.
