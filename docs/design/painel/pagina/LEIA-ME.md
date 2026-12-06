# As fotos da página do painel de TV

As fotos da página de verdade do painel, no `marialuisa-painel` (DEC-296), a 1920 por 1080, uma por estado. Para o Jean
conferir no iPad e para o revisor. Foram tiradas pelo teste da página (`testes/painel.mjs` de lá, no Chromium do
Playwright), com respostas inventadas no lugar do n8n: nenhum número aqui é de verdade.

| Foto | O estado |
| --- | --- |
| [`1-endereco.png`](1-endereco.png) | A primeira vez: a TV pede o endereço do painel, que fica só no notebook |
| [`2-pedir-o-codigo.png`](2-pedir-o-codigo.png) | Sem sessão: "Pedir o código" |
| [`3-digitar-o-codigo.png`](3-digitar-o-codigo.png) | O código do WhatsApp nas 6 casas, com 2 números digitados |
| [`4-normal.png`](4-normal.png) | Com sessão: os números, a cena com as passagens e os rótulos nas faixas |
| [`5-sem-rede.png`](5-sem-rede.png) | Sem rede: os últimos números, a hora deles e "sem dado novo" |
| [`6-desligado.png`](6-desligado.png) | O `geral.painel` desligado: como ligar |
| [`7-nada-espera.png`](7-nada-espera.png) | Nada espera o Jean: o número de cima sem o vermelho |
| [`8-numeros-que-faltam.png`](8-numeros-que-faltam.png) | O que a porta não mandou vira "—", nunca um número inventado |
| [`9-movimento-reduzido.png`](9-movimento-reduzido.png) | O movimento reduzido: o quadro não desliza e a cena não gira |

O teste também confere o console limpo, nada cortado nem fora da TV e nenhum pedido a outro endereço além da própria
página, da cdnjs e do endereço do painel.
