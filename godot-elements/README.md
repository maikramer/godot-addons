# godot-elements

Céu, clima, terreno, água e superfícies para Godot 4.8, a partir do fork do Vael de `bevy_elements` 0.8.1. A demonstração funciona sozinha. O [VaelGo](../../VaelGo/docs/ELEMENTS.md) usa a mesma extensão no mapa e no jogo.

![Entardecer sobre o lago na demonstração](docs/vale.png)

## Abrir

O projeto compilado abre pelo gerenciador do Godot ou com `godot` nesta pasta. Para reconstruir em Linux x86-64, use Git, CMake 3.22+, Python 3 e compilador C++20. O primeiro build baixa o godot-cpp.

```sh
tools/build.sh
godot --headless --import
godot --editor demo/vale.tscn
```

F6 executa a demonstração. Segure o botão direito para olhar. As teclas **1–4** mostram manhã, meio-dia, entardecer e [luar](docs/luar.png). As setas laterais mudam o clima. **L** gera um raio, **Espaço** pausa o relógio e **H** alterna as legendas. O observatório começa em 29 de junho de 2026. A vista 4 sobe acima das árvores e a demonstração amplia o disco da Lua em 2,5 vezes.

**F2** alterna entre o observatório e a [Bacia](demo/bacia.tscn). É possível abrir a Bacia diretamente com `godot demo/bacia.tscn`. Use **1–5** e clique para esculpir, **F** para criar uma fonte, **Shift+F** para drenar, **R** para deslocar água, **P** para pressionar o solo e **E** para alternar a erosão. **F5** salva o terreno e o clima em `user://elements_bacia_v1.save`. **F9** recupera esses dados. Consulte a [matriz de paridade dos módulos](docs/PARIDADE.md) para conferir os limites e os testes.

![Terreno, água, pedras e caminho na Bacia](docs/bacia.png)

## Instalar em outro projeto

Feche o editor de destino antes de atualizar a biblioteca nativa. Execute `tools/install.sh /caminho/do/projeto`. Sem argumento, o destino é `../../VaelGo`. Ative **Godot Elements** nos plugins do projeto para usar o painel de edição.

1. Crie um nó `Elements3D` chamado `Elements`. Use um `WorldEnvironment` chamado `Environment` e uma `DirectionalLight3D` chamada `Sun` como irmãos, ou ajuste os dois caminhos no inspetor.
2. Ajuste data (ano, mês, dia), latitude, longitude, fuso UTC, velocidade, perfil, semente e qualidade. O padrão acelera o relógio em 72 vezes. Um dia dura 20 minutos.
3. No painel **Elements**, ligue **Prévia do céu** e ajuste a hora e o clima. Desligar a prévia restaura o ambiente e a luz da cena. **Aplicar hora e clima** grava os parâmetros no nó com suporte a Ctrl+Z. Salve a cena normalmente.

```gdscript
@onready var sky: Elements3D = $Elements

func _ready() -> void:
    sky.thunder.connect(_on_thunder)
    sky.force_weather("Rain", 180.0)  # segundos do relógio do mundo
    print(sky.forecast(24), sky.history(7))
    print(sky.wind_at(Vector3.ZERO, 10.0))

func _on_thunder(at: Vector3, strength: float) -> void:
    print(at, strength)
```

`force_weather("Auto", 180.0)` devolve o controle ao calendário. O calendário continua enquanto há um clima forçado. A previsão cobre as próximas horas naturais. Os perfis são Temperate, Alpine, Desert, Tropical e Tundra. Os dez estados são Clear, PartlyCloudy, Overcast, Fog, Drizzle, Rain, Thunderstorm, Snow, Blizzard e DustStorm.

`state` contém data, hora, estação, clima atual, previsão corrente sem intervenção (`scheduled`), vento, temperatura, umidade, precipitação, visibilidade, poeira, umidade do solo e neve. `state.sky` inclui vetores, fase lunar, iluminância física e de jogo, medição e alvo de exposição. `updated`, `weather_changed`, `season_changed`, `lightning` e `thunder` permitem reagir às mudanças. O projeto hospedeiro fornece o áudio. Para controlar o tempo externamente, ative `external_clock`, escreva em `hours` (horas desde a meia-noite da data inicial, incluindo dias completos) e chame `advance(delta)`. Use `advance(0.0)` após um salto. Guarde `snapshot()` junto com o jogo e passe o dicionário para `restore()`.

## Origem e diferenças

- A GDExtension em C++20 contém a astronomia e a fotometria em `native/astronomy.cpp` e o calendário, a simulação de clima, o histórico e os raios em `native/climate.cpp`. As consultas de terreno, neve, vento e rochas ficam em `native/land.cpp`, `native/scatter.hpp` e `native/bindings.cpp`.
- Cada nó tem seu próprio estado. GDScript e C++ compartilham dicionários Godot. O JSON mantém a compatibilidade com os saves anteriores. O catálogo de 8.404 estrelas, o albedo lunar e as 24 malhas de rochas são dados em `native/data/` incorporados à biblioteca.
- A [alteração do Vael](VAEL_PATCH.md) separa a medição física da luz recebida pelo cenário. O ganho lunar chega a 20.000× a 5° de altura e a luz direcional tem altura mínima de 35°. O ganho do céu noturno chega a 3 milhões na luz ambiente. O céu visível e a medição não recebem esse ganho. O piso de exposição parte de EV 8.
- `compute/` contém 56 programas GLSL 450 derivados do fork. O Godot cria os recursos com RenderingDevice. O build confere os hashes das fontes e do SPIR-V em `native/data/compute.inc`. Para atualizar os programas depois de editar o GLSL, execute `godot --display-driver x11 --rendering-driver vulkan -s tools/bake_compute.gd`, depois `tools/build.sh`. A compilação normal usa os dados incluídos e funciona sem GPU.
- Para simular um terreno, adicione um `ElementsLandscape` ao lado de `Elements` e escolha o relevo, a resolução, o nível da água e os sistemas no inspetor. Com a simulação em andamento, use `sky.environment_at(posição)` para ler o último estado publicado. Sem esse nó, o céu funciona de forma independente. O VaelGo usa um adaptador para o relevo e a água do próprio jogo.

Veja [licença MIT](LICENSE-MIT), [Apache 2.0](LICENSE-APACHE) e [créditos do catálogo e mapa lunar](addons/godot_elements/PROVENANCE.md).

## Validar

Depois do build e da importação, execute `tools/test.sh` em uma sessão gráfica Linux com X11 e Vulkan. O script verifica o núcleo, o editor, as cenas e a cobertura das 56 entradas. O teste nativo reproduz 2.880 passos de clima de cinco perfis em janeiro e junho, compara as mudanças e amostras físicas com `tests/weather_reference.json` e verifica a continuação de um save anterior. Os logs e as capturas ficam em `.build/`. Para testar somente a parte nativa, use o comando abaixo.

```sh
godot --headless -s tests/kernel.gd
```
