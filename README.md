# godot-addons

Bibliotecas próprias para Godot 4.8, extraídas do Vael. Cada pasta é um projeto Godot completo e independente, com demonstração e testes. O jogo que as usa é o [VaelGo](../VaelGo/README.md).

| Pacote | Nós e classes | O que faz | Implementação |
| --- | --- | --- | --- |
| [godot-elements](godot-elements/README.md) | `Elements3D` | Céu, calendário, clima, terreno e hidrologia | C++ |
| [godot-fauna](godot-fauna/README.md) | `FaunaKernel` | Cérebros de animais e pessoas (Noetic) | C++ |
| [godot-fence](godot-fence/README.md) | `Fence3D` | Cercas, portões e cordas | C++ |
| [godot-flora](godot-flora/README.md) | Floresta e árvores | Árvores que crescem, caem e rebrotam | C++ |
| [godot-fluid](godot-fluid/README.md) | `FluidDomain3D`, `ShallowWater3D`, `FluidBuoyancy3D` | Água 3D e águas rasas | C++ |
| [godot-grass](godot-grass/README.md) | `GrassField3D`, `GrassScatter` | Relva, flores, espigas, vento e pisoteio | C++ e shader Godot |
| [godot-puppet](godot-puppet/README.md) | `Puppet3D` | Ragdoll ativo para humanoides | C++ |
| [godot-rocks](godot-rocks/README.md) | `Rock3D` | Afloramentos, jazidas, veios, cristais, lascas e seixos | C++, GDScript e shaders |

## Estrutura comum

- `addons/godot_<nome>/` contém o módulo instalado no jogo.
- Os painéis de Flora, Elements, Grass e Fence compartilham [world_tools](world_tools/). O instalador de cada pacote copia esse diretório para `addons/world_tools/`. Nos projetos de demonstração, o diretório é um link relativo. Habilite o plugin correspondente em Projeto → Configurações do projeto → Plugins. [Guia das ferramentas](../VaelGo/docs/WORLD_TOOLS.md).
- `native/` contém o código C++ e a integração via godot-cpp. Os scripts de jogo e do editor usam GDScript.
- `tests/`, `demo/`, `docs/`: testes, demonstração e documentação.
- Em pacotes com CMake, `tools/build.sh` compila a extensão. Em todos os pacotes, `tools/install.sh <projeto>` copia o addon para um jogo.
- `.build/` e `.godot/` são caches fora do git e podem ser apagados.
- Imagens e dados binários usam Git LFS. Clone este repositório ao lado do VaelGo, com o nome `godot-addons`.

## Regras de edição

- Edite aqui, nunca em `VaelGo/addons/godot_*`. Essas pastas são cópias que `install.sh` substitui.
- Nada do VaelGo entra num pacote. O que é próprio do jogo fica em `VaelGo/game/`, `elements/`, `flora/` e `fences/`.
- `VaelGo/tools/build.sh` compila e instala todos os pacotes.
- Bibliotecas de terceiros, como a LimboAI, ficam só em `VaelGo/addons/`. A lista está em [GAME.md](../VaelGo/docs/GAME.md).
- Para atualizar a partir do remoto, commitar e enviar, siga a [skill de ship](../VaelGo/.agents/skills/vaelgo-ship/SKILL.md): pré-voo, LFS, padrão dos commits e a ordem dos repositórios.

## Windows

`tools/windows.sh` compila todos os módulos para Windows x86-64 a partir do Linux e copia as DLLs para o VaelGo. Na primeira vez baixa o llvm-mingw para `.build/`.

## Android

`tools/android.sh` compila todos os módulos para Android arm64 com o NDK 28 e copia as bibliotecas para `bin/android/` do VaelGo. Defina `ANDROID_NDK_HOME` para usar outro NDK.
