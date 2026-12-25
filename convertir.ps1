# Convierte los .mkv de la carpeta videos/ a .mp4 para verlos en el navegador.
# Uso: powershell -ExecutionPolicy Bypass -File convertir.ps1
#
# - Video H.264 de 8 bits: se copia sin perder calidad. Otro codec: se recodifica (lento).
# - Audio: toma la pista en espanol (o la primera) y la deja en AAC estereo.
# - Subtitulos de texto: se guardan como .vtt junto al video.
# - Si el .mp4 ya existe, no se vuelve a convertir. El .mkv original no se toca.

$ffmpeg  = 'C:\ffmpeg\bin\ffmpeg.exe'
$ffprobe = 'C:\ffmpeg\bin\ffprobe.exe'
$carpeta = Join-Path $PSScriptRoot 'videos'

foreach ($mkv in Get-ChildItem -LiteralPath $carpeta -Recurse -File -Filter *.mkv) {
    $base    = Join-Path $mkv.DirectoryName $mkv.BaseName
    $destino = "$base.mp4"
    if (Test-Path -LiteralPath $destino) {
        Write-Host "Ya existe, se omite: $destino"
        continue
    }

    $pistas = (& $ffprobe -v error -show_streams -of json $mkv.FullName | Out-String | ConvertFrom-Json).streams
    $video  = $pistas | Where-Object { $_.codec_type -eq 'video' } | Select-Object -First 1
    $audios = @($pistas | Where-Object { $_.codec_type -eq 'audio' })
    if (-not $video) {
        Write-Warning "Sin pista de video o archivo danado: $($mkv.Name)"
        continue
    }

    if ($video.codec_name -eq 'h264' -and $video.pix_fmt -eq 'yuv420p') {
        $opcionesVideo = @('-c:v', 'copy')
    } else {
        $opcionesVideo = @('-c:v', 'libx264', '-preset', 'fast', '-crf', '20', '-pix_fmt', 'yuv420p')
    }

    $opciones = @('-map', "0:$($video.index)") + $opcionesVideo
    $audio = $audios | Where-Object { $_.tags.language -eq 'spa' } | Select-Object -First 1
    if (-not $audio) { $audio = $audios | Select-Object -First 1 }
    if ($audio) {
        $opciones += @('-map', "0:$($audio.index)", '-c:a', 'aac', '-ac', '2', '-b:a', '192k')
    }

    # Se escribe en un archivo temporal para no dejar un .mp4 a medias.
    $temporal = "$base.tmp.mp4"
    Write-Host "Convirtiendo: $($mkv.Name)"
    & $ffmpeg -v error -stats -y -i $mkv.FullName @opciones -movflags +faststart $temporal
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Fallo la conversion: $($mkv.Name)"
        continue
    }
    Move-Item -LiteralPath $temporal -Destination $destino

    $textos = $pistas | Where-Object { $_.codec_type -eq 'subtitle' -and $_.codec_name -in 'subrip', 'ass', 'ssa', 'mov_text', 'webvtt' }
    foreach ($sub in $textos) {
        $idioma = if ($sub.tags.language) { $sub.tags.language } else { 'und' }
        $vtt = "$base.$idioma.$($sub.index).vtt"
        & $ffmpeg -v error -y -i $mkv.FullName -map "0:$($sub.index)" $vtt
    }

    Write-Host "Listo: $destino"
}
