# godot-grass

Cobertura vegetal para Godot 4.8 em Linux x86-64. O projeto abre um prado em `demo.tscn`. O nó `GrassField3D` usa a câmera atual do viewport e coordenadas de mundo em metros, com Y para cima. A origem da malha de terreno é independente da origem dos blocos.

## Instalar

Use CMake 3.22+, Git e um compilador C++20. O build fixa o godot-cpp 10.0.1. O addon instalado contém a biblioteca nativa, os scripts, o shader, os presets e a licença MIT de [bevy-grass](https://github.com/GEMI/bevy-grass). Reinicie o editor depois de atualizar a biblioteca.

```sh
tools/build.sh
godot --headless --import
godot
tools/install.sh ../../VaelGo
```

## Usar no editor

Adicione um `GrassField3D` à cena e escolha um dos 39 presets em **Preset**. Comece por `FLOWERING_MEADOW`, `WHEAT_FIELD` ou `PASTURE`. A prévia segue a câmera da primeira vista 3D. **Preview In Editor** desliga a prévia sem afetar o jogo.

Em **Palette**, selecione **Style Index** e **Plant Index**. A planta 0 é a base, as seguintes têm fração e agrupamento próprios. Os campos de altura, cor, vento, tufos, folhas, espigas e flores vêm da paleta. O Inspector converte cores entre sRGB e linear. Ctrl+S grava apenas as alterações em `palette_edits` na cena. A seta de reposição recupera o valor importado.

## Terreno e interação

Sem configuração adicional o chão é plano em Y = 0. Para integrar um terreno, atribua `sample_grid` antes do primeiro frame. O callback recebe o canto em metros (`Vector2i`) e o lado da grade. Devolve um `PackedFloat32Array` em ordem Z, X, com um valor de Y por metro e NaN para buracos. Ele roda no `WorkerThreadPool`, por isso use dados imutáveis ou um provedor seguro para threads. Mantenha o objeto que fornece o callback vivo até os jobs terminarem. Após editar, chame `invalidate(a, b, raio)` com as pontas 3D do traço.

- `style_map` aceita `styles` (array de paletas como em `presets.json`), `plots` (nome, índice `style`, `center` e `size` em XZ e `yaw` em radianos), `side` e `cell`. O limite é de 16 plantas por estilo e 1.024 plantas no conjunto. Use `rebuild = true` se substituir os dados em execução.
- `mask` recebe `side × side` pares RG8 centrados na origem. R é cobertura, G é o índice da paleta. G = 255 proíbe plantação. Uma parcela pode preencher uma clareira de R = 0. Em sobreposições ganha a de menor área.
- Para pisoteio, adicione o corpo ao grupo `grass_tramplers` ou chame `trample(posição, raio, força)`. O grupo lê cápsula, cilindro, esfera ou caixa e aceita metadados `grass_radius`, `grass_strength` e `grass_max_height`. Use `trample_actor(corpo, raio, força)` para manter um contato contínuo. A cada atualização a 30 Hz, contatos consecutivos do mesmo corpo formam um segmento de até 2 m. Intervalos sem contato e deslocamentos maiores iniciam outra marca. A textura cobre 32 m a 25 cm por amostra e guarda a pressão separada do deslocamento lateral. O rastro desaparece em cerca de 1,5 s.
- `ripple(posição, raio, duração)` lança uma onda radial que dobra a vegetação e recua. A duração padrão é 0,75 s. O shader combina até quatro ondas simultâneas e preserva as pegadas.
- `wind` dá direção e intensidade horizontal. `gust_front` contém posição XZ, largura e força da frente. `tint` é um multiplicador linear e `snow` controla a cobertura de neve. O material aceita `snow_height_range` com as altitudes de início e fim da transição. A propriedade `wetness` varia de 0 a 1 e controla o brilho e a inclinação das folhas após a chuva. A velocidade integrada do vento desloca as ondas sem girar o padrão quando a direção muda.

## Renderização

A GDExtension `GrassScatter` gera buffers determinísticos de 12 × 12 m. Cada job recebe uma configuração imutável. A thread principal publica até quatro blocos por frame. Na câmera em perspectiva, a extensão separa os blocos de capacidade plena em quatro áreas de 6 × 6 m. A divisão ocorre na geração e mantém os mesmos pontos de amostragem e as mesmas raízes. Cada área usa até dois MultiMeshes, um para lâminas e espigas e outro para plantas com flores. Os blocos de capacidade reduzida permanecem inteiros. Recompile a extensão para ativar `tile_patches`. Com um binário antigo o nó continua a usar `tile` e blocos inteiros. A posição, largura e altura estão no transform. `INSTANCE_CUSTOM` guarda a linha da paleta, a mancha de cor, a semente e a ordem de redução de densidade.

Os blocos distantes mantêm apenas 1/2, 1/4 ou 1/8 das instâncias conforme a distância. O gerador guarda os índices finais de cada faixa de ordenação, com até 256 faixas por lote. A seleção inclui a última faixa parcial e o shader ajusta a visibilidade individual das raízes. Assim a densidade não depende de uma estimativa pela quantidade de plantas do lote. A malha próxima acrescenta duas folhas laterais por raiz, quatro triângulos ao todo. Elas diminuem entre 4,5% e 8% do raio. O detalhe próximo usa a distância ao ponto mais próximo da área com 1 m de margem. Os vértices das folhas e das pétalas convergem para a forma da malha seguinte antes da troca. O último nível começa quando o centro do bloco ultrapassa 50% do raio. A densidade começa a cair aos 10%, o desaparecimento final aos 90%. A vista ortográfica usa o detalhe intermediário. O Godot faz o descarte pelo volume do bloco, a profundidade, a iluminação e as sombras. O shader espacial deforma os vértices e esculpe as flores sem transparência nem descarte de fragmentos.

| Perfil | Raio | Densidade base | Limite selecionado | Sombras |
|---|---:|---:|---:|---|
| Low | 40 m | 0,6 | 100.000 | desligadas |
| Medium | 70 m | 0,8 | 280.000 | perto |
| High | 100 m | 1 | 520.000 | perto |
| Ultra | 150 m | 1 | 1.200.000 | todo o campo |

`stats()` separa instâncias residentes e selecionadas antes do descarte pelo Godot. Um nó acompanha uma câmera. Os limites da tabela são de seleção, a memória residente inclui a margem para deslocamento. Cada instância usa 64 bytes no buffer de entrada.

## Testar

```sh
godot --headless -s tests/grass.gd
godot --display-driver x11 --rendering-driver vulkan --resolution 1280x720 --disable-vsync -s tests/render.gd
godot --display-driver x11 --rendering-driver vulkan --resolution 1280x720 --disable-vsync -s tests/bench.gd
```

O primeiro teste verifica os 39 presets, limites de máscaras, parcelas, determinismo, densidade, declive, altitude, edição e mudança de câmera. O segundo captura os três presets do fork em `.build/` e verifica umidade, pisoteio, ondas, altitude da neve e degelo. Também compara as malhas dos dois lados de cada transição com a câmera parada, vento desligado e sem sombras da vegetação. O último mede tempo de frame no prado isolado, após 40 frames de aquecimento, durante 180 frames por configuração. O resultado inclui o motor e a apresentação da janela. Acrescente `-- --ultra` ao comando de medição para executar apenas o perfil Ultra e a referência com relva desligada.
