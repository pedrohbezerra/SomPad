# SomPad

App nativo para macOS (SwiftUI) para disparar áudios e músicas, no estilo de um soundpad.

## Recursos

- Organize os áudios em **colunas** (blocos), na ordem em que serão tocados.
- **Clique** em um áudio para tocar. Ele toca uma única vez e, ao terminar, o app fica em silêncio.
- Clicar em outro áudio troca na hora; clicar no que está tocando para.
- Botão **Parar** (ou tecla `Esc`) para tudo.
- Arraste arquivos ou pastas do Finder para uma coluna, ou use "Adicionar áudios".
- Arraste áudios para reordenar ou mover entre colunas; botão direito para renomear, mover, mostrar no Finder ou remover.
- Controle de volume, barra de progresso e tempo restante.
- Tudo é salvo automaticamente em `~/Library/Application Support/SomPad/dados.json`.

Formatos: mp3, m4a, wav, aiff, flac e outros suportados pelo macOS.

## Compilar

Requer macOS 13+ e as ferramentas do Xcode (`swiftc`).

```bash
./build.sh
open SomPad.app
```

O script gera `SomPad.app` nesta pasta. Arraste-o para a pasta Aplicativos se quiser.
