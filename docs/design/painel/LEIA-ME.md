# O protótipo do painel de TV

Esta pasta guarda o desenho do painel de TV da Maria Luísa (o passo 3 do ADR 0004 do `saas-standards`, DEC-281): a
pesquisa e o protótipo, para o Jean aprovar antes de a página ser construída no `marialuisa-painel`. Para o Jean, para
quem constrói a página e para o revisor.

- [`pesquisa.md`](pesquisa.md): o que as fontes dizem sobre uma TV lida de longe e o que isso muda no desenho.
- [`prototipo.html`](prototipo.html): a prancheta, com dados inventados. Os estados ficam no alto: normal, nada espera,
  sem conexão, a entrada (pedir o código e digitar o código) e movimento reduzido.
- [`capturas/`](capturas/): uma foto de cada estado em 1920 por 1080, a resolução da TV.
- O fluxo (o que aparece, em que ordem e de onde vem cada número) está em
  [`docs/fluxo/painel.md`](../../fluxo/painel.md).

## Como ver

- No iPad: abrir as fotos de `capturas/` aqui no GitHub, ou o link da prancheta que vai na descrição do PR (ela mostra
  o movimento).
- No computador: baixar o `prototipo.html` e abrir no navegador. Com `?captura` no fim do endereço, a TV ocupa a tela
  inteira, como ficará no notebook ligado à TV.

## O que o protótipo decide

- **A ordem da tela segue o fluxo:** o "esperam você" no alto, à esquerda, o maior número da tela; o andar com as 6
  salas dos papéis no meio; os dois negócios à direita, com 4 números cada (os abordados hoje, os leads de 30 dias,
  as reuniões dos próximos 7 dias e, na RXSync, as clínicas em acompanhamento; na AVX, os pedidos de orçamento); a
  verba e a hora embaixo.
- **Só uma cor de alerta,** no "esperam você", e só quando algo espera. Quando nada espera, o número fica apagado e a
  frase diz "nada espera você".
- **O 3D é só CSS,** sem biblioteca: o andar gira devagar (90 segundos de um lado ao outro), as salas de quem trabalhou
  na última hora pulsam, e a cena inteira se desloca poucos pixels a cada minuto, por causa da TV LCD (DEC-223). Com o
  movimento reduzido ligado no aparelho, ficam só o deslocamento e as cores.
- **O tamanho do texto vai pela altura da TV:** o mesmo desenho serve numa TV de 43 ou de 65 polegadas.
- **Sem conexão,** a tela fica mais apagada e a hora diz "sem dado novo desde esta hora".

## Questões abertas para o Jean

- Q-133: o Jean aprova o protótipo? Até a aprovação, a página não é construída (ADR 0004).
