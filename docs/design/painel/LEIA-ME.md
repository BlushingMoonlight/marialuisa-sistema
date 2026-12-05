# O protótipo do painel de TV

Esta pasta guarda o desenho do painel de TV da Maria Luísa (o passo 3 do ADR 0004 do `saas-standards`): a pesquisa e o
protótipo, para o Jean aprovar antes de a página ser construída no `marialuisa-painel`. É o protótipo 2 (DEC-286),
feito depois de o Jean não aprovar o primeiro (DEC-281). Para o Jean, para quem constrói a página e para o revisor.

- [`pesquisa.md`](pesquisa.md): o mapa dos agentes ao vivo, o 3D, o quadro de indicadores e a TV lida de longe, com as
  fontes.
- [`prototipo.html`](prototipo.html): a prancheta, com dados inventados que se mexem sozinhos. Os estados ficam no alto:
  normal, nada espera, sem conexão, a entrada (pedir o código e digitar o código) e movimento reduzido.
- [`capturas/`](capturas/): uma foto de cada estado em 1920 por 1080, a resolução da TV.
- O fluxo (o que aparece, em que ordem e de onde vem cada número) está em
  [`docs/fluxo/painel.md`](../../fluxo/painel.md).

## Como ver

- No iPad: o link da prancheta que vai na descrição do PR (ela mostra o movimento) ou as fotos de `capturas/` aqui no
  GitHub.
- No computador: baixar o `prototipo.html` e abrir no navegador. Com `?captura` no fim do endereço, a TV ocupa a tela
  inteira, como ficará no notebook ligado à TV.

## O que o protótipo decide

- **No alto, os indicadores:** o "esperam você" (o único bloco vermelho, e só quando algo espera), os passos da última
  hora com a linha dos 60 minutos, os abordados de hoje, os leads dos 30 dias, as reuniões dos 7 dias, o teto do dia num
  medidor e a hora da leitura.
- **À esquerda, a empresa agora, em 3D:** os 6 papéis são esferas, cada uma com o nome, o que está fazendo agora (um tipo
  da lista fixa do fluxo, seção 3.1) e os passos de hoje; o n8n fica no meio, porque os papéis não falam direto um com
  o outro; o Jean, a internet e os contatos ficam fora, em cinza. Cada passagem vira um
  ponto de luz que anda de quem mandou até quem recebeu; a esfera que recebe pulsa. A cena gira sozinha, uma volta a cada
  2 minutos e meio.
- **À direita, os dois negócios,** com o mesmo desenho: os 4 números, as colunas dos 30 dias e o funil (abordados,
  responderam, leads e o resultado do negócio).
- **Embaixo:**
  - as frentes contra a meta (uma só para a empresa), com quem a pôs e quando, a barra dos contatos da amostra e os
    resultados;
  - os passos por hora de hoje, por papel;
  - a verba do mês, com o gasto, a linha da verba e a projeção.
- **Cor:** uma cor por papel, sempre com o nome escrito ao lado; o verde com "✓" só na meta batida; a cor de atenção com
  "freada" só na frente parada. Nunca pizza.
- **Sem conexão,** o quadro fica apagado, os pontos param e a hora diz "sem dado novo".
- **Movimento reduzido** (no aparelho ou no estado do alto): a cena para de girar, e a ligação só se acende quando há
  passagem.

## Questões abertas para o Jean

- Q-134: o Jean aprova o protótipo 2? Até a aprovação, a página não é construída (ADR 0004).
- Q-135: uma meta por frente? Hoje a meta é uma só para a empresa (DEC-222).
