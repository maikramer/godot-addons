# godot-flora

Vegetação procedural para Godot 4.8, com projeto de demonstração e um addon reutilizável. A versão local usa Linux x86-64 e Forward+.

![Bordo japonês no bosque de demonstração](docs/bosque.png)

## Experimentar

Abra `demo/grove.tscn` e pressione F5. Também é possível executar `godot` na raiz. As setas percorrem os 22 presets. N troca a semente, Espaço faz o exemplar crescer, 1–4 mudam a estação e V dispara uma rajada. F isola a planta central. Arraste com o botão direito para orbitar e gire a roda para aproximar. O clique esquerdo acerta o tronco de uma árvore do bosque ao redor.

Na aba **Flora**, use **Plantar árvore** em uma cena 3D. A posição inicial vem do nó selecionado ou da origem da cena. Selecione a FloraTree3D, altere um parâmetro e aplique. Ctrl+Z desfaz a alteração. O painel mostra os campos numéricos disponíveis na espécie. É possível exportar `.tree.ron` e `.tree.yaml`. O inspetor aceita um arquivo em `species_file` e acompanha alterações salvas quando `follow_file` está ligado. O arquivo tem prioridade sobre `source_ron`, que tem prioridade sobre `preset`.

No pincel **Bosque**, **Variar copas por posição** usa a semente do modelo e a posição horizontal de plantio para gerar árvores diferentes. O nó guarda a semente mesmo se mudar de lugar. Desligue a opção para repetir o modelo. Em uma árvore selecionada, **Nova semente** incrementa a semente sem mudar os campos editados. Use Ctrl+Z para desfazer.

## Compilar e instalar

A primeira compilação requer Git, CMake 3.22+, um compilador C++20 e acesso ao repositório do godot-cpp. Feche as instâncias que carregaram a biblioteca antes de substituí-la.

```sh
tools/build.sh
godot --headless --import
godot --editor demo/grove.tscn
# Para atualizar a cópia embutida no VaelGo
tools/install.sh ../../VaelGo
```

O script de build fixa o godot-cpp 10.0.1-stable. O jogo e a compilação da extensão usam C++20, GDScript e shaders do Godot. O binário gerado fica em `addons/godot_flora/bin/`. Ao instalar em outro projeto, importe os recursos e habilite **Godot Flora** em Plugins. Em um pacote exportado, inclua os arquivos de parâmetros externos e o JSON do mapa entre os recursos adicionais. O pacote de distribuição e outras plataformas ainda precisam de validação.

## Estrutura

- [Gerador](native/generator.cpp) em C++20. Seleciona a espécie, aplica os campos numéricos, lê as formas de RON e YAML usadas pelas árvores e consulta os dados de referência. [Crescimento](native/growth.cpp) constrói um esqueleto recursivo com bifurcações e ramos pendentes, gera malhas em três níveis de detalhe e produz a tabela de crescimento da GPU. [Distribuição](native/scatter.cpp) usa discos de Poisson e ruído por bosque. [Corte](native/cut.cpp) recorta os triângulos e fecha a seção do tronco.
- [C++](native/bindings.cpp) transfere os buffers, adapta os índices de triângulos, oferece consultas espaciais em XZ e expõe a grade de fogo. [O atlas](native/atlas.cpp) rasteriza oito vistas na CPU. As camadas de madeira e copa respondem ao clima no shader.
- [FloraLibrary](addons/godot_flora/library.gd) separa geração em WorkerThreadPool da criação de ArrayMesh e materiais na thread principal. [FloraTree3D](addons/godot_flora/tree.gd) trabalha com exemplares individuais e crescimento CPU ou GPU conforme a espécie. Idade negativa indica maturidade.
- [FloraForest3D](addons/godot_flora/forest.gd) agrupa instâncias por variante, nível de detalhe e sombra em MultiMesh. Mantém as poses por identificador durante a entrada e a saída da área. Uma árvore com alterações individuais pode sair do lote. A câmera ortográfica escolhe o detalhe pelo zoom.
- `batch_size` divide os dois níveis mais detalhados em quadrados de lado dado em metros. Com zero, o padrão, cada lote pode ocupar todo o bosque. Quadrados menores permitem descartar árvores fora da câmera ou das cascatas de sombra, mas podem aumentar as chamadas de desenho.
- [Shader](addons/godot_flora/flora.gdshader) usa vento, rajada, umidade, neve, doença, fogo, floração, frutos, coloração sazonal e abertura da copa em torno da linha de visão. Os estilos Natural, Painterly e Toon usam as normais geradas pelo núcleo. A transição entre níveis dos lotes usa máscaras complementares na tela.

### Forma e detalhe das árvores geradas

- `branches.recursion` conta gerações depois dos ramos primários. Com 1, cada ramo primário já pode produzir ramos secundários. A posição dos ramos segue o ângulo de filotaxia, com variação dentro de intervalos ao longo do ramo pai. A base do tronco ganha anéis para as raízes e `mesh.collar_enabled` reforça as inserções de perto.
- [Folhagem](native/foliage.hpp) usa o estilo, a orientação e a distribuição da espécie. As folhas largas têm uma nervura elevada, as frondes têm folíolos e os frutos têm volume. `foliage.fruit.share` controla a proporção de frutos. `growth.leaf_threshold` atrasa a abertura das folhas em cada ramo, tanto na CPU como na GPU.
- Cada nível distante reduz a quantidade de folhas e simplifica as formas, mantendo os pontos de inserção das folhas retidas. O tronco e os ramos primários permanecem por padrão. Os limites explícitos `min1` e `min2` continuam disponíveis. Os três níveis compartilham um limite de 4.096 nós na estrutura da árvore e cada nível permite até 300 mil vértices de folhas, flores e frutos somados.
- Copas mais densas aumentam a geometria de perto. Por exemplo, com `{"op":"pool","preset":"oak","seed":-178945123}`, tronco e folhas somam 29.230, 5.129 e 1.960 vértices nos três níveis. Sementes fora da biblioteca mantêm o resultado entre execuções da mesma versão, mas podem mudar de forma ao atualizar o gerador.

As texturas de folhas escaneadas têm quatro amostras. Cada folha gerada usa um quadrante, com margem para a filtragem. Os bordos têm folhas lobadas de perto. Os ramos das coníferas usam dois triângulos por tufo e o shader reduz a separação entre as agulhas quando ficam menores que um pixel. Na primavera as flores próximas têm cinco pétalas. O atlas distante usa duas camadas para madeira e folhas e acrescenta uma terceira se houver flores. A chave `layers` informa a quantidade de camadas em `FloraKernel.impostor`.

Em perspectiva, `adaptive_lod` ajusta os limites de distância de 40% a 100% conforme tamanho da malha, escala e campo de visão. A câmera ortográfica continua usando o zoom. A opção não altera os raios de sombras ou colisões. Nos lotes caducifólios, uma cópia da madeira de cada nível ocupa memória adicional por variante para evitar o envio da copa durante a dormência. O lote volta a usar a árvore completa ao surgirem flores ou folhas.

## Dados de referência

A pasta `addons/godot_flora/templates/` contém os 22 presets do fork bevy_flora 0.51.0, inclusive Fir e HighCrownFir, uma textura de nervuras e os três modelos de frutos. Foram capturados do gerador de origem antes da migração e ocupam cerca de 48 MiB. Cada `.flora` começa pelo tamanho descomprimido em um inteiro de 32 bits little-endian, seguido da saída de `var_to_bytes` comprimida com Zstandard. O kernel lê esses dados por `FileAccess` e usa `bytes_to_var` com objetos desabilitados.

O projeto consumidor pode versionar em `res://data/flora_templates/` as próprias árvores. No VaelGo, os 110 MiB desse diretório preservam as 102 variantes adultas de 15 espécies, com a geometria, colisões e posições de frutos originais. A chave compara o conteúdo do arquivo de espécie e a variante. O gerador C++ assume quando a fonte ou os parâmetros mudam. As reinstalações preservam essa pasta. Para copiar uma biblioteca autorada entre projetos, use `FLORA_AUTHORED_DATA=/caminho/absoluto/para/flora_templates tools/install.sh /projeto/destino`.

O plugin **Godot Flora** inclui as duas pastas de dados pelo `EditorExportPlugin`. Se o plugin estiver desativado na exportação, acrescente `*.flora` ao filtro de arquivos externos do preset. Mantenha separadamente a inclusão do JSON do mapa e dos arquivos RON e YAML usados pelo projeto.

## Usar em outra cena

```gdscript
extends Node3D

func _ready() -> void:
    var mata := FloraForest3D.new()
    mata.species = {"carvalho": {"preset": "oak", "variants": 4}}
    mata.ground = func(_p: Vector3) -> float: return 0.0
    add_child(mata)
    mata.plant("entrada", "carvalho", Transform3D.IDENTITY)
    mata.scatter(Rect2(-80, -80, 160, 160), ["carvalho"], 6.0, 123)
```

Inclua uma Camera3D ativa. As poses são globais. A função `ground` fornece a altura em cada ponto. Os troncos derrubados usam corpos rígidos e precisam de colisão física no chão. `viewer` define o alvo visível através das copas. `pushers` aceita até 24 nós ativos no shader, com o metadado opcional `radius`. O sinal `generated` informa quando uma variante está disponível.

| Operação | API |
| --- | --- |
| Consultar | `index.nearby`, `stations`, `pools`, `ripe` |
| Reagir ao ambiente | `shake`, `gust`, `recolor`, `condition`, `ignite`, `extinguish`, `snow_at` |
| Interagir | `pick`, `collect`, `chop`, `buck`, `extract` |
| Acompanhar | `harvest`, `tree_landed`, `tree_bucked`, `tree_burnt`, `tree_mature`, `fruit_fell` |
| Persistir | `save_state` e `load_state` depois de recriar as estações com os mesmos IDs |

## Validação e limites

```sh
godot --headless -s tests/catalog.gd
godot --headless -s tests/procedural.gd
godot --headless --path ../../VaelGo -s "$PWD/tests/authored.gd"
godot --headless -s tests/forest.gd
godot --rendering-driver vulkan -s tests/mesh.gd
godot --rendering-driver vulkan -s tests/render.gd
godot --disable-vsync --resolution 1280x720 -s tests/forest_bench.gd -- --shots
godot --headless --editor demo/grove.tscn -- --flora-dock-test
```

O teste `forest_bench.gd` mede um bosque de 1.600 árvores de cinco espécies e vinte variantes. Após 75 quadros de aquecimento, coleta 180 quadros no verão e repete no inverno. Os tempos estão em milissegundos. Use a mesma GPU, câmera e resolução e evite outras cargas gráficas. As capturas opcionais são feitas após cada medição.

O catálogo verifica sementes, RON/YAML, cortes, crescimento, frutos, fogo e o índice com 100 mil posições. Se o mapa do VaelGo estiver presente, gera as variantes reais. Isso não mede o custo de renderizar 100 mil árvores. O teste da floresta cobre colheita independente, entalhe, queda, impacto, toras, rebrota e restauração. As capturas ficam em `.build/`.

O teste `authored.gd` compara cada variante do mapa com a referência serializada. O teste `procedural.gd` gera os 22 modelos com semente editada e confere índices, normais, limites e redução de detalhe. Também verifica ramificação, identificação dos frutos, espaçamento mínimo, intervalo das toras e crescimento.

A paridade exata da geometria vale para as formas adultas de referência. Para outras sementes e ajustes, o gerador C++ reproduz as regras principais de distribuição e ramificação. A curvatura, os colares, o desenho das folhas, o formato dos frutos na copa, o amadurecimento e alguns parâmetros de malha podem diferir do fork. O crescimento GPU das referências interpola 33 amostras por espécie. O leitor implementa os campos e o formato de arquivos de árvore e não cobre a sintaxe geral de RON ou YAML. Verifique as espécies personalizadas no editor antes de incorporá-las ao mapa.

A iluminação, a física de queda, o atlas e as folhas soltas são adaptações para Godot. A grade de fogo simula uma região de cada vez. Iniciar um foco distante desloca a grade e mantém as marcas de queima nas árvores. Folhas e frutos já soltos são efeitos transitórios. O salvamento guarda as colheitas por árvore. A equivalência visual e de desempenho com o renderer original continua em avaliação.

[Licença do bevy_flora](LICENSE.bevy_flora) · [Texturas CC0](addons/godot_flora/CREDITS.md) · [Integração no VaelGo](../../VaelGo/docs/FLORA.md)

## Exportação procedural para CelerOS

O [FloraTree3D](addons/godot_flora/tree.gd) oferece o hook opcional `_c3d_export()`. Ele usa a mesma consulta de parâmetros do Inspector, incluindo arquivo RON ou YAML, preset, semente, campos e cores. O [núcleo dos galhos](addons/godot_flora/branching.h) é compilado tanto na extensão do Godot quanto no módulo nativo da S31. Recompile com `tools/build.sh` e reinstale com `tools/install.sh /caminho/do/projeto` para atualizar a extensão e o cabeçalho juntos.

O C3D envia apenas os parâmetros necessários. Na abertura, a placa escolhe os galhos principais e constrói uma copa de baixa resolução. A idade é uma aproximação estática. A [integração e seus limites](../../C3D/docs/godot-flora.md) ficam documentados no C3D.
