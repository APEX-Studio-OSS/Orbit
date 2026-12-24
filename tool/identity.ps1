param([Parameter(Mandatory)][string]$Identity)
# Compile densities and independent animation masks from the supplied alpha.
# No bezier approximation of the logo or manual tracing.
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$res='android/app/src/main/res'
$dir='assets/identity'
[void](New-Item -ItemType Directory -Force $dir)
$master=[Drawing.Bitmap]::new((Resolve-Path "$Identity/Orbit-Approved.png").Path)
$mask=[Drawing.Bitmap]::new((Resolve-Path "$Identity/Orbit-Monochrome.png").Path)
if ($master.Width -ne 1254 -or $mask.Width -ne 1024){throw 'Unexpected artwork'}
function Write-OrbitDensity([Drawing.Image]$source,[int]$pixels,[int]$side,[string]$path) {
  $dest=[Drawing.Bitmap]::new($side,$side)
  $g=[Drawing.Graphics]::FromImage($dest)
  $g.InterpolationMode='HighQualityBicubic'
  $g.PixelOffsetMode='HighQuality'
  $p=[int](($side-$pixels)/2)
  $g.DrawImage($source,$p,$p,$pixels,$pixels)
  $g.Dispose()
  $dest.Save((Join-Path $pwd $path),[Drawing.Imaging.ImageFormat]::Png)
  $dest.Dispose()
}
$area=[Drawing.Rectangle]::new(0,0,1024,1024)
$format=[Drawing.Imaging.PixelFormat]::Format32bppArgb
$data=$mask.LockBits($area,[Drawing.Imaging.ImageLockMode]::ReadOnly,$format)
$raw=[byte[]]::new(4194304)
[Runtime.InteropServices.Marshal]::Copy($data.Scan0,$raw,0,$raw.Length)
$mask.UnlockBits($data)
# Four disconnected shapes (two ring halves, diagonal, satellite).
$queue=[Collections.Generic.Queue[int]]::new()
$id=[byte[]]::new(1048576)
$groups=@{}
$n=0
for($i=0;$i -lt $id.Length;$i++){
 if($id[$i] -or $raw[$i*4+3] -lt 16){continue}
 $n++
 if ($n -gt 250){throw 'Alpha noise'}
 $queue.Enqueue($i)
 $id[$i]=$n
 $count=0
 while($queue.Count){
  $v=$queue.Dequeue()
  $count++
  foreach($j in (($v-1024),($v+1024),($v-1),($v+1))){
   if(!$id[$j] -and $raw[$j*4+3] -ge 16){$id[$j]=$n;$queue.Enqueue($j)}
  }
 }
 if($count -gt 200){$groups[$n]=$count;"part=$n pixels=$count x=$($i%1024) y=$($i -shr 10)"}
}
if($groups.Count -ne 4){throw "Unexpected mask components $($groups.Count)"}
$parts=@($groups.Keys|Sort-Object)
$dot=$parts[1];$slash=$parts[2]
$rgba=@{}
foreach($k in 'ring','slash','dot','light','dark','mono'){$rgba[$k]=[byte[]]::new($raw.Length)}
for($i=0;$i -lt $id.Length;$i++){
 $a=$raw[4*$i+3]
 if(!$a){continue}
 $v=$id[$i]
 if(!$v){foreach($j in (($i-1024),($i+1024),($i-1),($i+1))){if($id[$j]){$v=$id[$j];break}}}
 $part=if($v -eq $slash){'slash'}elseif($v -eq $dot){'dot'}else{'ring'}
 foreach($k in $part,'mono','light','dark'){
  $color=if($k -eq 'light'){if($v -eq $dot){0x0095d0}else{0x091729}}elseif($k -eq 'dark' -and $v -eq $dot){0x55c3f7}else{0xffffff}
  $target=$rgba[$k];$o=4*$i
  $target[$o]=$color -band 255
  $target[$o+1]=($color -shr 8) -band 255
  $target[$o+2]=$color -shr 16
  $target[$o+3]=$a
 }
}
$images=@{}
foreach($k in $rgba.Keys) {
 $im=[Drawing.Bitmap]::new(1024,1024)
 $data=$im.LockBits($area,[Drawing.Imaging.ImageLockMode]::WriteOnly,$format)
 [Runtime.InteropServices.Marshal]::Copy($rgba[$k],0,$data.Scan0,$raw.Length)
 $im.UnlockBits($data)
 $images[$k]=$im
 if($k -ne 'mono'){Write-OrbitDensity $im 640 640 "$dir/$k.png"}
}
# The Android window paints frame zero only. Flutter traces the actual path.
$launch=@{}
foreach($mode in 'light','dark'){
 $data=$rgba.ring.Clone()
 for($i=0;$i -lt $data.Length;$i+=4){
  $data[$i+3]=[byte]($data[$i+3]*.055)
  if($mode -eq 'light'){$data[$i]=41;$data[$i+1]=23;$data[$i+2]=9}
 }
 $initial=[Drawing.Bitmap]::new(1024,1024)
 $locked=$initial.LockBits($area,[Drawing.Imaging.ImageLockMode]::WriteOnly,$format)
 [Runtime.InteropServices.Marshal]::Copy($data,0,$locked.Scan0,$data.Length)
 $initial.UnlockBits($locked)
 $launch[$mode]=$initial
}
foreach($entry in @{mdpi=1;hdpi=1.5;xhdpi=2;xxhdpi=3;xxxhdpi=4}.GetEnumerator()){
 $density=$entry.Value
 $dst="$res/mipmap-$($entry.Key)"
 [void](New-Item -ItemType Directory -Force $dst)
 Write-OrbitDensity $master (48*$density) (48*$density) "$dst/ic_launcher.png"
 # Keep the outer end of the diagonal inside the central 66 dp circle.
 Write-OrbitDensity $images.dark (76*$density) (108*$density) "$dst/orbit_foreground.png"
 Write-OrbitDensity $images.mono (76*$density) (108*$density) "$dst/orbit_themed.png"
 Write-OrbitDensity $images.mono (24*$density) (24*$density) "$dst/orbit_tile.png"
 foreach($mode in 'light','dark'){
  $path=if($mode -eq 'light'){"$res/drawable-$($entry.Key)"}else{"$res/drawable-night-$($entry.Key)"}
  [void](New-Item -ItemType Directory -Force $path)
  Write-OrbitDensity $launch[$mode] (192*$density) (288*$density) "$path/orbit_start.png"
 }
}
$images.Values|ForEach-Object{$_.Dispose()};$master.Dispose();$mask.Dispose()
