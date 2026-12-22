# Cobertura do fork bevy_elements 0.8.1 do Vael

A referência é o grupo `ElementsPlugins` de [plugin.rs](../../../bevy_extensions/vendor/bevy_elements/src/plugin.rs), mais as integrações opcionais de voxel e flora. O projeto tem dois caminhos de uso.

- [Bacia](../demo/bacia.tscn) combina `Elements3D` e `ElementsLandscape`. Execute `godot demo/bacia.tscn` na raiz de godot-elements ou use F2 no observatório. A cena é independente do VaelGo. O terreno, o clima, a água, os caminhos e as rochas pertencem à simulação local.
- [VaelGo](../../../VaelGo/docs/ELEMENTS.md) usa `Elements3D` e [host.gd](../addons/godot_elements/host.gd). Mantém a autoridade do terreno voxel, de godot-fluid, da flora e dos telhados do jogo. A chuva altera o aspecto da água no jogo. Só o terreno da biblioteca injeta precipitação no cálculo de volume.

![Bacia com água, caminho e rochas](bacia.png)

## Módulos e pontos de entrada

| Módulo do fork | Implementação e forma de verificar |
|---|---|
| Climate | `Elements3D` fornece relógio, calendário, cinco perfis, estações, dez climas, transições, previsão, histórico e restauração. Consulte `state`, `history()` e `forecast()`. |
| Celestial | O núcleo calcula efemérides, fases, exposição e iluminância. `sky.gdshader` desenha o céu, a Lua e 8.404 estrelas. Os ganhos noturnos do Vael atuam na iluminação da cena. |
| Wind | `motion.gd` simula forçantes, rajadas, advecção, divergência e projeção numa grade móvel de 32 × 16 × 32. `wind_at()` fornece a leitura local. Sem simulação usa o modelo analítico. |
| Terrain | `ElementsField` gera superfícies planas, colinas, montanhas e dunas, importa um mapa de alturas, aceita cinco pincéis e oferece `raycast()`, consultas, gravação e restauração. |
| Hydrology | `field.advance()` calcula vazão, profundidade, velocidade, erosão hidráulica e térmica, transporte de sedimentos e chuva. Até 64 fontes ou sumidouros e 64 caixas de abrigo. |
| Water | `landscape.gdshader` usa a profundidade, o fluxo, o sedimento, normais e espuma. O leito recorta a margem. `field.fill_to()` inicializa um corpo de água. |
| GroundCover | Umidade, poças, compactação, deriva, abrigo e degelo. Consulte `ground_look`, `snow_depth`, `snow_density` e `sinkage` no campo. |
| Dust | Transporte de areia pelo vento em `field.gd`. A precipitação de poeira também responde a `DustStorm`. |
| Trails | `motion.imprint()` registra pressão e orientação, combina as marcas e recupera a superfície em uma janela móvel de 128 × 128 células de 4 cm. O jogo combina pressão e marcas visuais de maior alcance. |
| Paths | `set_paths()` recebe linhas com largura, tipo e sulcos. A consulta devolve `path` e `on_path`. A Bacia usa uma estrada de cascalho. |
| Waves | `motion.displace()` aceita elipsoides orientados e velocidade vertical pelo deslocamento entre quadros. Três escalas de onda geram esteiras e espuma. Consulte `wave_at()`. |
| Fog | A visibilidade governa a névoa distante. Na Bacia, um `FogVolume` recebe uma textura 3D de 64 × 16 × 64 com densidade local e cortinas de chuva em Forward+. |
| Cloud | `atmosphere.gd` calcula ruído, distribuição de cobertura, sombra, integração volumétrica e resolução temporal. A Bacia usa o cubemap de seis faces e a sombra. `atmosphere.image()` expõe a imagem integrada. |
| Lightning | Processo de descargas do fork, canais ramificados, clarão e sinais `lightning` e `thunder`. O jogo fornece o som com atraso pela distância. |
| Precipitation | Até 4.096 partículas simuladas na Bacia, com colisão e cálculo de respingos. O renderizador mostra chuva, neve e poeira. `effects.gd` também oferece partículas independentes e âncora ortográfica. |
| Weathered | Modelo nativo de material e `weather.gdshaderinc` para água, alteração de cor, rugosidade e neve. `stone.gdshader` acrescenta escorrimento. |
| HeatHaze | `ElementsSurface.heat(altura, largura)` cria uma malha com refração em tela. Adicione-a à cena sobre cada emissor de calor. |
| Rocks | `scatter()` consulta o relevo, cria pedras facetadas determinísticas e agrupa as instâncias por geometria em `MultiMesh`. |
| Voxel, opcional | `field.snowy_voxel(posição, sdf, gradiente)` combina o volume existente e a camada de neve no topo. O teste inclui uma cavidade. O hospedeiro decide quando reconstruir a malha e os colisores. |
| Flora, opcional | [elements/vael.gd](../../../VaelGo/elements/vael.gd) alimenta godot-flora com vento local, umidade, estação e neve. A vegetação e a amostragem de solo pertencem ao VaelGo. |

## Consultas e persistência

Use metros, eixo Y para cima e posições XZ para o campo. Mantenha rotação e escala do nó de terreno na identidade e altura do nó em zero. A resolução quadrada vai de 32 a 1024, em múltiplos de 32. O tamanho de célula e a posição do domínio precisam coincidir ao restaurar o campo.

```gdscript
var local := $Elements.environment_at(global_position)
var vento: Vector3 = local.wind
var luz_fisica: float = local.illuminance
var profundidade: float = local.get("water_depth", 0.0)
```

A consulta usa a última leitura publicada. O campo informa a idade em segundos em `age`. Fora da área, apenas os valores disponíveis são retornados. A iluminância usa a medição física e a transmissão local das nuvens. Os ganhos de jogabilidade ficam em `state.sky`.

Na Bacia, F5 e F9 usam `FileAccess.store_var` e `get_var(false)`. As camadas binárias incluem rocha, areia, água, fluxo, velocidade, sedimento, neve e umidade. Caminhos, fontes, abrigos e estado do céu também são salvos. As ondas, as pegadas, as partículas e o histórico temporal do renderizador são transitórios. Os slots do VaelGo seguem o formato próprio do jogo.

## Validação e diferenças abertas

Execute [tools/test.sh](../tools/test.sh) depois de [compilar e importar](../README.md). O teste cruza os nomes do catálogo compilado com as chamadas de [campo](../tests/field.gd), [movimento](../tests/motion.gd) e [atmosfera](../tests/atmosphere.gd). Falha se alguma das 56 entradas não for exercitada, se a execução falhar ou se o Godot reportar erro. Os testes também verificam conservação de volume em bacia fechada, abrigo da chuva e da neve, restauração, geração CPU/GPU, deslocamento das janelas, ondas, sombras, céu e editor.

O ambiente validado foi Godot 4.8 estável, Linux x86-64, Vulkan e Forward+. O núcleo roda sem janela. O campo de GPU requer RenderingDevice. Os passes compartilham um dispositivo local e publicam dados para o renderizador por leituras agrupadas. A Bacia acompanha uma câmera por domínio.

A malha regular do Godot substitui a subdivisão por distância do Bevy. As rochas usam grupos de geometria. A atmosfera usa uma aproximação da iluminação de entrada do Bevy e uma imagem temporal separada de 320 × 180, sem ligação direta ao buffer de profundidade da cena principal. O calor usa uma malha por emissor. O efeito de neve voxel é consultável e o jogo mantém sua colisão original. Os testes medem cobertura e comportamentos específicos. Ainda falta comparar lado a lado a saída visual, o custo de cada passe e o comportamento em mapas extensos com o fork.
