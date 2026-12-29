B=/tmp/bep/x/BepInEx/core; M="/mnt/user-data/uploads/The Long Drive/TheLongDrive_Data/Managed"
echo "using BepInEx;[BepInPlugin(\"$2\",\"$3\",\"$4\")]public class P:BaseUnityPlugin{}" >/tmp/m.cs; mcs -target:library -out:$1 /tmp/m.cs -r:$B/BepInEx.dll "-r:$M/UnityEngine.CoreModule.dll" "-r:$M/UnityEngine.dll" -r:/usr/lib/mono/4.5/Facades/netstandard.dll
