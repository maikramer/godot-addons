# godot-rocks

Pedras procedurais para Godot 4.8. Abra `project.godot` e use F6 em [demo/gallery.tscn](demo/gallery.tscn) ou F5 no projeto. A cena mostra os sete perfis, cristais e fragmentos. O pacote usa GDScript e shaders espaciais, sem dependências externas, autoloads ou configuração de variáveis globais.

## Instalar

Para testar a extensão opcional `RockSculpt` no Linux, execute `tools/build.sh` antes de instalar. Ela expõe as direções da icosfera em C++. A geração de `Rock3D` continua em GDScript e o instalador omite a extensão quando não há biblioteca compilada.

Na pasta `godot-rocks`, execute o instalador ou copie apenas `addons/godot_rocks/` para a mesma pasta relativa do jogo.

```sh
tools/install.sh /caminho/do/projeto
```

Abra o projeto de destino no Godot e crie um nó **Rock3D**. O Inspector mostra o resultado das alterações na cena. A classe é registrada pelo próprio script, sem ativar um plugin.

| Propriedade | Efeito |
| --- | --- |
| `profile` | `Boulder` bloco, `Slab` laje, `Mesa` arenito em patamares, `AlpineSpur` pico, `TidalShelf` costa, `Deposit` jazida, `Pebble` seixo |
| `rock_seed` | Determina forma e orientação do veio. A mesma combinação de perfil e semente reproduz a malha. |
| `solid` | Gera um corpo estático com a superfície triangular. Use escala uniforme na física. |
| `mineral` | `none`, `aquamarine`, `amethyst`, `topaz` ou `iron_ore`. Seixos não têm veio. |
| `fragments` | Agrupa lascas num MultiMesh em chão plano junto de blocos e jazidas. |
| `climate` | Umidade, musgo e neve, de 0 a 1 em cada componente. |

## Criar e atingir uma jazida

```gdscript
func _ready() -> void:
	var rock := Rock3D.new()
	rock.profile = "Deposit"
	rock.rock_seed = 37
	rock.mineral = "amethyst"
	rock.fragments = true
	add_child(rock)
	rock.set_damage(0.6, Vector3(0.3, 0.5, 0.6))
```

Passe o ponto local do contato, por exemplo `rock.to_local(hit.position)` após um raio em coordenadas globais. Use `rock.set_damage(0.0)` para restaurar o veio. O jogo controla os golpes, a coleta e a persistência. Alterar perfil, semente, colisão, mineral ou fragmentos recria a formação no fim do quadro e limpa o dano visual. O clima pode mudar sem reconstruir a malha.

Para muitas cópias, gere uma única `ArrayMesh` com `rock.generate_mesh()` e compartilhe-a entre instâncias ou salve-a com `ResourceSaver.save`. Essa malha contém a forma e o material base. O veio usa parâmetros por instância e as inclusões, lascas e colisão são nós separados.

## Integrar com cenas existentes

- [geometry.gd](addons/godot_rocks/geometry.gd) gera seixos e os níveis de detalhe. [outcrop.gd](addons/godot_rocks/outcrop.gd) combina volumes esculpidos por planos para formar blocos, jazidas e maciços.
- [formation.gd](addons/godot_rocks/formation.gd) lê malhas e mapas do formato de exportação offline. Use `read_mesh` para cada nível de detalhe, `read_columns` para as colunas de jazidas e `collision` para aplicar a escala às formas. Esses arquivos são opcionais. As formas geradas por `Rock3D` têm um algoritmo próprio e não reproduzem os maciços do exportador a partir da semente original.
- [lode.gd](addons/godot_rocks/lode.gd) aplica o veio a um `MeshInstance3D` com o shader do pacote. [inclusions.gd](addons/godot_rocks/inclusions.gd) posiciona os cristais com raios sobre a malha. Passe o mesmo nó de cristal principal, irmão da superfície, às duas funções se houver um.
- Para chão irregular, deixe `fragments` desligado e chame `Rock3D.Talus.scatter(formation, sample_ground)` com a formação já na árvore. Ela precisa de um filho `Stone` do tipo `MeshInstance3D`. Adicione o resultado como filho da formação. A função de terreno recebe X e Z globais e devolve `{"ground": altura}` ou `{}` para descartar. As chaves `road_y`, `deck` e profundidade `depth` positiva também impedem a colocação.
- Os shaders `stone.gdshader` e `pebble.gdshader` aceitam mapas externos. O primeiro usa `mineral`, `moss` e `relief`. O segundo usa `grain` e `relief`. O shader `procedural.gdshader` do nó gera a textura sem esses mapas.

## Verificar

```sh
tools/test.sh
godot --headless -s tests/rocks.gd
```

O primeiro comando instala o addon num projeto temporário vazio e roda a mesma suíte. Os testes cobrem as sementes, as colisões, o clima, o dano, a edição e a reabertura de cena.
