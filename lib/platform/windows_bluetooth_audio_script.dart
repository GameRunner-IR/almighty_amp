// Windows Bluetooth audio workaround helper.
//
// This script is written to a temporary file at runtime and executed with
// Windows PowerShell. It uses the documented KSPROPSETID_BtAudio one-shot
// disconnect/reconnect properties (KSPROPERTY_ONESHOT_DISCONNECT and
// KSPROPERTY_ONESHOT_RECONNECT) through Core Audio. It never toggles the
// Bluetooth radio or disconnects any device other than the matched endpoint.
//
// Inputs (environment): NUX_BT_AUDIO_MODE, NUX_BT_AUDIO_NAME,
// NUX_BT_AUDIO_PAIRS. Output: one tab-separated result line.
const String windowsBluetoothAudioScript = r'''

$ErrorActionPreference = 'Stop'
$mode = $env:NUX_BT_AUDIO_MODE
$wanted = $env:NUX_BT_AUDIO_NAME
$pairsToken = $env:NUX_BT_AUDIO_PAIRS
$source = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class NuxBtAudio
{
    const uint OneShotReconnect = 0;
    const uint OneShotDisconnect = 1;
    const uint KsPropertyTypeGet = 0x1;
    const uint StgmRead = 0;
    const uint ClsCtxAll = 0x17;

    static readonly Guid MMDeviceEnumeratorClsid = new Guid("bcde0395-e52f-467c-8e3d-c4579291692e");
    static readonly Guid DeviceTopologyIid = new Guid("2a07407e-6497-4a18-9787-32f79bd0d98f");
    static readonly Guid KsControlIid = new Guid("28f54685-06fd-11d2-b27a-00a0c9223196");
    static readonly Guid PropertySetBtAudio = new Guid("7fa06c40-b8f6-4c7e-8556-e8c33a12e54d");
    static readonly Guid DeviceProperties = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0");
    static readonly Guid DeviceInterfaceProperties = new Guid("026e516e-b814-414b-83cd-856d6fef4822");
    static readonly Guid DeviceContainerProperties = new Guid("8c7ed206-3f8a-4827-b3ab-ae9e1faefc6c");

    [DllImport("ole32.dll")]
    static extern int PropVariantClear(ref PropVariant value);

    sealed class Endpoint
    {
        public string EndpointId;
        public string FilterId;
        public Guid? ContainerId;
        public string InterfaceName;
        public string FriendlyName;
        public bool IsActive;
        public bool IsBluetooth;
    }

    sealed class Pair
    {
        public string EndpointId;
        public string FilterId;
    }

    static INuxMMDeviceEnumerator CreateEnumerator()
    {
        Type type = Type.GetTypeFromCLSID(MMDeviceEnumeratorClsid, true);
        return (INuxMMDeviceEnumerator)Activator.CreateInstance(type);
    }

    static List<Endpoint> Enumerate()
    {
        List<Endpoint> result = new List<Endpoint>();
        INuxMMDeviceEnumerator enumerator = CreateEnumerator();
        INuxIMMDeviceCollection collection;
        enumerator.EnumAudioEndpoints(
            EDataFlow.All,
            DeviceState.Active | DeviceState.Unplugged | DeviceState.NotPresent,
            out collection);
        uint count;
        collection.GetCount(out count);
        for (uint i = 0; i < count; i++)
        {
            INuxIMMDevice device;
            collection.Item(i, out device);
            string filterId = GetConnectedFilterId(device);
            if (filterId == null) continue;
            string endpointId;
            try { device.GetId(out endpointId); }
            catch (Exception) { endpointId = null; }
            DeviceState state;
            device.GetState(out state);
            Guid? containerId = null;
            string interfaceName = null;
            string friendlyName = null;
            try
            {
                INuxIPropertyStore store;
                device.OpenPropertyStore(StgmRead, out store);
                containerId = ReadGuid(store, new PropertyKey(DeviceContainerProperties, 2));
                interfaceName = ReadString(store, new PropertyKey(DeviceInterfaceProperties, 2));
                friendlyName = ReadString(store, new PropertyKey(DeviceProperties, 14));
            }
            catch (Exception)
            {
            }
            Endpoint ep = new Endpoint();
            ep.EndpointId = endpointId;
            ep.FilterId = filterId;
            ep.ContainerId = containerId;
            ep.InterfaceName = interfaceName;
            ep.FriendlyName = friendlyName;
            ep.IsActive = state == DeviceState.Active;
            ep.IsBluetooth = IsBluetoothFilter(filterId);
            result.Add(ep);
        }
        return result;
    }

    static string GetConnectedFilterId(INuxIMMDevice endpoint)
    {
        try
        {
            Guid iid = DeviceTopologyIid;
            object instance;
            endpoint.Activate(ref iid, ClsCtxAll, IntPtr.Zero, out instance);
            INuxIDeviceTopology topology = (INuxIDeviceTopology)instance;
            INuxIConnector connector;
            topology.GetConnector(0, out connector);
            string id;
            connector.GetDeviceIdConnectedTo(out id);
            return id;
        }
        catch (Exception)
        {
            return null;
        }
    }

    static bool IsBluetoothFilter(string filterId)
    {
        return filterId.IndexOf(@"\\?\bthenum", StringComparison.OrdinalIgnoreCase) >= 0
            || filterId.IndexOf(@"\\?\bthhfenum", StringComparison.OrdinalIgnoreCase) >= 0;
    }

    static string ReadString(INuxIPropertyStore store, PropertyKey key)
    {
        try
        {
            PropVariant value;
            store.GetValue(ref key, out value);
            try
            {
                if (value.VarType != 31) return null;
                return Marshal.PtrToStringUni(value.Value);
            }
            finally
            {
                PropVariantClear(ref value);
            }
        }
        catch (Exception)
        {
            return null;
        }
    }

    static Guid? ReadGuid(INuxIPropertyStore store, PropertyKey key)
    {
        try
        {
            PropVariant value;
            store.GetValue(ref key, out value);
            try
            {
                if (value.VarType != 72 || value.Value == IntPtr.Zero) return null;
                return (Guid)Marshal.PtrToStructure(value.Value, typeof(Guid));
            }
            finally
            {
                PropVariantClear(ref value);
            }
        }
        catch (Exception)
        {
            return null;
        }
    }

    static List<string> Split(string wanted)
    {
        List<string> result = new List<string>();
        if (wanted == null) return result;
        string[] parts = wanted.Split('|');
        for (int i = 0; i < parts.Length; i++)
        {
            string p = parts[i].Trim();
            if (p.Length > 0) result.Add(p);
        }
        return result;
    }

    static bool NameMatches(string name, string candidate)
    {
        if (String.IsNullOrEmpty(name) || String.IsNullOrEmpty(candidate)) return false;
        name = name.Trim();
        candidate = candidate.Trim();
        if (name.Length == 0 || candidate.Length == 0) return false;
        int index = name.IndexOf(candidate, StringComparison.OrdinalIgnoreCase);
        while (index >= 0)
        {
            bool leftBoundary = index == 0 || !Char.IsLetterOrDigit(name[index - 1]);
            int end = index + candidate.Length;
            bool rightBoundary = end == name.Length || !Char.IsLetterOrDigit(name[end]);
            if (leftBoundary && rightBoundary) return true;
            index = name.IndexOf(candidate, index + 1, StringComparison.OrdinalIgnoreCase);
        }
        return false;
    }

    static List<Endpoint> FindEndpoints(List<string> candidates)
    {
        List<Endpoint> all = Enumerate();
        List<Endpoint> matched = new List<Endpoint>();
        for (int i = 0; i < all.Count; i++)
        {
            Endpoint e = all[i];
            if (!e.IsBluetooth) continue;
            for (int c = 0; c < candidates.Count; c++)
            {
                if (NameMatches(e.InterfaceName, candidates[c]) ||
                    NameMatches(e.FriendlyName, candidates[c]))
                {
                    matched.Add(e);
                    break;
                }
            }
        }
        if (matched.Count > 0)
        {
            Guid? container = null;
            for (int i = 0; i < matched.Count; i++)
            {
                if (matched[i].ContainerId.HasValue)
                {
                    container = matched[i].ContainerId;
                    break;
                }
            }
            if (container.HasValue)
            {
                List<Endpoint> byContainer = new List<Endpoint>();
                for (int i = 0; i < all.Count; i++)
                {
                    Endpoint e = all[i];
                    if (e.IsBluetooth && e.ContainerId.HasValue && e.ContainerId.Value == container.Value)
                    {
                        byContainer.Add(e);
                    }
                }
                if (byContainer.Count > 0) matched = byContainer;
            }
        }
        return matched;
    }

    /// Active endpoints when possible, otherwise every endpoint of the device.
    static List<Endpoint> ActionEndpoints(List<Endpoint> endpoints)
    {
        List<Endpoint> active = new List<Endpoint>();
        for (int i = 0; i < endpoints.Count; i++)
        {
            if (endpoints[i].IsActive && !String.IsNullOrEmpty(endpoints[i].FilterId))
            {
                active.Add(endpoints[i]);
            }
        }
        if (active.Count > 0) return active;
        List<Endpoint> all = new List<Endpoint>();
        for (int i = 0; i < endpoints.Count; i++)
        {
            if (!String.IsNullOrEmpty(endpoints[i].FilterId)) all.Add(endpoints[i]);
        }
        return all;
    }

    static List<Pair> ToPairs(List<Endpoint> endpoints)
    {
        List<Pair> pairs = new List<Pair>();
        List<string> seen = new List<string>();
        for (int i = 0; i < endpoints.Count; i++)
        {
            Endpoint e = endpoints[i];
            if (String.IsNullOrEmpty(e.FilterId)) continue;
            string key = (e.EndpointId == null ? "" : e.EndpointId) + "\n" + e.FilterId;
            if (seen.Contains(key)) continue;
            seen.Add(key);
            Pair p = new Pair();
            p.EndpointId = e.EndpointId;
            p.FilterId = e.FilterId;
            pairs.Add(p);
        }
        return pairs;
    }

    static bool AnyActive(List<Endpoint> endpoints)
    {
        for (int i = 0; i < endpoints.Count; i++)
        {
            if (endpoints[i].IsActive) return true;
        }
        return false;
    }

    static string DisplayName(List<Endpoint> endpoints, string wanted)
    {
        for (int i = 0; i < endpoints.Count; i++)
        {
            if (endpoints[i].IsActive && !String.IsNullOrEmpty(endpoints[i].FriendlyName))
                return endpoints[i].FriendlyName.Trim();
        }
        for (int i = 0; i < endpoints.Count; i++)
        {
            if (!String.IsNullOrEmpty(endpoints[i].FriendlyName)) return endpoints[i].FriendlyName.Trim();
        }
        for (int i = 0; i < endpoints.Count; i++)
        {
            if (!String.IsNullOrEmpty(endpoints[i].InterfaceName)) return endpoints[i].InterfaceName.Trim();
        }
        return wanted;
    }

    static bool Send(List<string> filterIds, uint propertyId)
    {
        if (filterIds.Count == 0) return false;
        INuxMMDeviceEnumerator enumerator = CreateEnumerator();
        int ok = 0;
        for (int i = 0; i < filterIds.Count; i++)
        {
            try
            {
                INuxIMMDevice filterDevice;
                enumerator.GetDevice(filterIds[i], out filterDevice);
                Guid iid = KsControlIid;
                object instance;
                filterDevice.Activate(ref iid, ClsCtxAll, IntPtr.Zero, out instance);
                INuxIKsControl ks = (INuxIKsControl)instance;
                KsProperty property = new KsProperty();
                property.Set = PropertySetBtAudio;
                property.Id = propertyId;
                property.Flags = KsPropertyTypeGet;
                uint returned;
                int hr = ks.KsProperty(
                    ref property,
                    (uint)Marshal.SizeOf(typeof(KsProperty)),
                    IntPtr.Zero,
                    0,
                    out returned);
                if (hr >= 0) ok++;
            }
            catch (Exception)
            {
            }
        }
        return ok > 0;
    }

    static List<string> FilterIds(List<Pair> pairs)
    {
        List<string> result = new List<string>();
        for (int i = 0; i < pairs.Count; i++)
        {
            if (!result.Contains(pairs[i].FilterId)) result.Add(pairs[i].FilterId);
        }
        return result;
    }

    static bool? EndpointActive(string endpointId)
    {
        if (String.IsNullOrEmpty(endpointId)) return null;
        try
        {
            INuxMMDeviceEnumerator enumerator = CreateEnumerator();
            INuxIMMDevice endpoint;
            enumerator.GetDevice(endpointId, out endpoint);
            DeviceState state;
            endpoint.GetState(out state);
            return state == DeviceState.Active;
        }
        catch (Exception)
        {
            return null;
        }
    }

    static bool WaitForPairsState(List<Pair> pairs, bool expectedActive, List<string> candidates, int timeoutMs)
    {
        int elapsed = 0;
        while (true)
        {
            bool anyActive = false;
            bool sawKnown = false;
            for (int i = 0; i < pairs.Count; i++)
            {
                bool? active = EndpointActive(pairs[i].EndpointId);
                if (!active.HasValue) continue;
                sawKnown = true;
                if (active.Value) anyActive = true;
            }
            if (pairs.Count > 0 && sawKnown)
            {
                if (expectedActive && anyActive) return true;
                if (!expectedActive && !anyActive) return true;
            }
            else
            {
                // Endpoint IDs can disappear while Windows rebuilds the audio
                // stack. Fall back to name-based enumeration.
                List<Endpoint> found = FindEndpoints(candidates);
                if (found.Count > 0 && AnyActive(found) == expectedActive) return true;
            }
            if (elapsed >= timeoutMs) return false;
            Thread.Sleep(120);
            elapsed += 120;
        }
    }

    static string EncodePairs(List<Pair> pairs)
    {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < pairs.Count; i++)
        {
            if (i > 0) sb.Append("\n");
            sb.Append(pairs[i].EndpointId == null ? "" : pairs[i].EndpointId);
            sb.Append("\t");
            sb.Append(pairs[i].FilterId == null ? "" : pairs[i].FilterId);
        }
        if (sb.Length == 0) return "";
        return Convert.ToBase64String(Encoding.UTF8.GetBytes(sb.ToString()));
    }

    static List<Pair> DecodePairs(string token)
    {
        List<Pair> result = new List<Pair>();
        if (String.IsNullOrEmpty(token)) return result;
        try
        {
            string text = Encoding.UTF8.GetString(Convert.FromBase64String(token));
            string[] lines = text.Split('\n');
            for (int i = 0; i < lines.Length; i++)
            {
                string line = lines[i].Trim();
                if (line.Length == 0) continue;
                string[] parts = line.Split('\t');
                Pair p = new Pair();
                p.EndpointId = parts.Length > 0 ? parts[0] : "";
                p.FilterId = parts.Length > 1 ? parts[1] : "";
                if (!String.IsNullOrEmpty(p.FilterId)) result.Add(p);
            }
        }
        catch (Exception)
        {
        }
        return result;
    }

    static string Clean(string value)
    {
        if (value == null) return "";
        return value.Replace("\t", " ").Replace("\r", " ").Replace("\n", " ");
    }

    static string Result(string status, bool was, bool now, List<Pair> pairs, string name)
    {
        return status + "\t" + (was ? "1" : "0") + "\t" + (now ? "1" : "0") + "\t" + EncodePairs(pairs) + "\t" + Clean(name);
    }

    public static string List()
    {
        StringBuilder sb = new StringBuilder();
        List<Endpoint> endpoints = Enumerate();
        for (int i = 0; i < endpoints.Count; i++)
        {
            Endpoint e = endpoints[i];
            sb.Append(e.IsBluetooth ? "BT" : "OTHER");
            sb.Append("\t").Append(e.IsActive ? "ACTIVE" : "INACTIVE");
            sb.Append("\t").Append(Clean(e.InterfaceName));
            sb.Append("\t").Append(Clean(e.FriendlyName));
            sb.Append("\t").Append(e.ContainerId.HasValue ? e.ContainerId.Value.ToString() : "");
            sb.Append("\t").Append(e.FilterId);
            sb.Append("\t").Append(e.EndpointId);
            sb.Append("\n");
        }
        return sb.ToString();
    }

    public static string Run(string mode, string wanted, string pairsToken)
    {
        try
        {
            List<string> candidates = Split(wanted);

            if (mode == "list") return List();

            if (mode == "reconnect" && !String.IsNullOrEmpty(pairsToken))
            {
                List<Pair> cached = DecodePairs(pairsToken);
                List<Endpoint> found = FindEndpoints(candidates);
                if (found.Count > 0 && AnyActive(found))
                {
                    return Result("ALREADY_CONNECTED", true, true, cached, DisplayName(found, wanted));
                }
                bool sent = Send(FilterIds(cached), OneShotReconnect);
                if (!sent)
                {
                    List<Endpoint> fresh = FindEndpoints(candidates);
                    if (fresh.Count > 0)
                    {
                        List<Pair> freshPairs = ToPairs(ActionEndpoints(fresh));
                        sent = Send(FilterIds(freshPairs), OneShotReconnect);
                        if (freshPairs.Count > 0) cached = freshPairs;
                    }
                }
                bool now = WaitForPairsState(cached, true, candidates, 2500);
                return Result(sent ? (now ? "OK" : "STILL_DISCONNECTED") : "SEND_FAILED", true, now, cached, DisplayName(found, wanted));
            }

            List<Endpoint> endpoints = FindEndpoints(candidates);
            if (endpoints.Count == 0) return Result("NOT_FOUND", false, false, null, wanted);
            List<Endpoint> action = ActionEndpoints(endpoints);
            List<Pair> pairs = ToPairs(action);
            bool was = AnyActive(endpoints);
            string name = DisplayName(endpoints, wanted);

            if (mode == "state")
            {
                return Result("STATE", was, was, pairs, name);
            }

            if (mode == "disconnect")
            {
                if (!was) return Result("ALREADY_DISCONNECTED", false, false, pairs, name);
                bool sent = Send(FilterIds(pairs), OneShotDisconnect);
                bool connected = WaitForPairsState(pairs, false, candidates, 2500) ? false : AnyActive(FindEndpoints(candidates));
                if (!sent) return Result("SEND_FAILED", true, connected, pairs, name);
                return Result(connected ? "STILL_CONNECTED" : "OK", true, connected, pairs, name);
            }

            if (mode == "reconnect")
            {
                if (was) return Result("ALREADY_CONNECTED", true, true, pairs, name);
                bool sent = Send(FilterIds(pairs), OneShotReconnect);
                bool now = WaitForPairsState(pairs, true, candidates, 2500);
                return Result(sent ? (now ? "OK" : "STILL_DISCONNECTED") : "SEND_FAILED", false, now, pairs, name);
            }

            if (mode == "cycle")
            {
                if (!was) return Result("ALREADY_DISCONNECTED", false, false, pairs, name);
                bool sent = Send(FilterIds(pairs), OneShotDisconnect);
                if (!sent) return Result("SEND_FAILED", true, true, pairs, name);
                bool disconnected = WaitForPairsState(pairs, false, candidates, 2500);
                if (!disconnected) return Result("STILL_CONNECTED", true, true, pairs, name);
                Thread.Sleep(300);
                bool sent2 = Send(FilterIds(pairs), OneShotReconnect);
                if (!sent2)
                {
                    List<Endpoint> fresh = FindEndpoints(candidates);
                    if (fresh.Count > 0)
                    {
                        List<Pair> freshPairs = ToPairs(ActionEndpoints(fresh));
                        sent2 = Send(FilterIds(freshPairs), OneShotReconnect);
                        if (freshPairs.Count > 0) pairs = freshPairs;
                    }
                }
                bool now = WaitForPairsState(pairs, true, candidates, 2500);
                return Result(sent2 ? (now ? "OK" : "STILL_DISCONNECTED") : "SEND_FAILED", true, now, pairs, name);
            }

            return Result("UNKNOWN_MODE", false, false, pairs, name);
        }
        catch (Exception ex)
        {
            string message = ex.GetType().Name + ": " + ex.Message;
            message = message.Replace("\t", " ").Replace("\r", " ").Replace("\n", " ");
            return "ERROR\t0\t0\t\t" + message;
        }
    }
}

[StructLayout(LayoutKind.Sequential)]
struct PropertyKey
{
    public Guid FormatId;
    public uint PropertyId;
    public PropertyKey(Guid f, uint p) { FormatId = f; PropertyId = p; }
}

[StructLayout(LayoutKind.Sequential)]
struct PropVariant
{
    public ushort VarType;
    public ushort Reserved1;
    public ushort Reserved2;
    public ushort Reserved3;
    public IntPtr Value;
    public IntPtr Value2;
}

[StructLayout(LayoutKind.Sequential)]
struct KsProperty
{
    public Guid Set;
    public uint Id;
    public uint Flags;
}

[Flags]
enum DeviceState : uint
{
    Active = 0x1,
    Disabled = 0x2,
    NotPresent = 0x4,
    Unplugged = 0x8,
}

enum EDataFlow
{
    Render = 0,
    Capture = 1,
    All = 2,
}

[ComImport, Guid("a95664d2-9614-4f35-a746-de8db63617e6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface INuxMMDeviceEnumerator
{
    void EnumAudioEndpoints(EDataFlow dataFlow, DeviceState stateMask, out INuxIMMDeviceCollection devices);
    void GetDefaultAudioEndpoint(EDataFlow dataFlow, int role, out INuxIMMDevice endpoint);
    void GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out INuxIMMDevice device);
    void RegisterEndpointNotificationCallback(IntPtr client);
    void UnregisterEndpointNotificationCallback(IntPtr client);
}

[ComImport, Guid("0bd7a1be-7a1a-44db-8397-cc5392387b5e"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface INuxIMMDeviceCollection
{
    void GetCount(out uint count);
    void Item(uint index, out INuxIMMDevice device);
}

[ComImport, Guid("d666063f-1587-4e43-81f1-b948e807363f"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface INuxIMMDevice
{
    void Activate(ref Guid iid, uint clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object instance);
    void OpenPropertyStore(uint stgmAccess, out INuxIPropertyStore properties);
    void GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
    void GetState(out DeviceState state);
}

[ComImport, Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface INuxIPropertyStore
{
    void GetCount(out uint count);
    void GetAt(uint index, out PropertyKey key);
    void GetValue(ref PropertyKey key, out PropVariant value);
    void SetValue(ref PropertyKey key, ref PropVariant value);
    void Commit();
}

[ComImport, Guid("2a07407e-6497-4a18-9787-32f79bd0d98f"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface INuxIDeviceTopology
{
    void GetConnectorCount(out uint count);
    void GetConnector(uint index, out INuxIConnector connector);
    void GetSubunitCount(out uint count);
    void GetSubunit(uint index, out IntPtr subunit);
    void GetPartById(uint id, out IntPtr part);
    void GetDeviceId([MarshalAs(UnmanagedType.LPWStr)] out string id);
    void GetSignalPath(IntPtr from, IntPtr to, [MarshalAs(UnmanagedType.Bool)] bool rejectMixedPaths, out IntPtr parts);
}

[ComImport, Guid("9c2c4058-23f5-41de-877a-df3af236a09e"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface INuxIConnector
{
    void GetConnectorType(out int type);
    void GetDataFlow(out int flow);
    void ConnectTo(INuxIConnector connectTo);
    void Disconnect();
    void IsConnected([MarshalAs(UnmanagedType.Bool)] out bool connected);
    void GetConnectedTo(out INuxIConnector connectedTo);
    void GetConnectorIdConnectedTo([MarshalAs(UnmanagedType.LPWStr)] out string id);
    void GetDeviceIdConnectedTo([MarshalAs(UnmanagedType.LPWStr)] out string id);
}

[ComImport, Guid("28f54685-06fd-11d2-b27a-00a0c9223196"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface INuxIKsControl
{
    [PreserveSig]
    int KsProperty(ref KsProperty property, uint propertyLength, IntPtr propertyData, uint dataLength, out uint bytesReturned);
    [PreserveSig]
    int KsMethod(IntPtr method, uint methodLength, IntPtr methodData, uint dataLength, out uint bytesReturned);
    [PreserveSig]
    int KsEvent(IntPtr ksEvent, uint eventLength, IntPtr eventData, uint dataLength, out uint bytesReturned);
}
'@
Add-Type -TypeDefinition $source -Language CSharp | Out-Null
[NuxBtAudio]::Run($mode, $wanted, $pairsToken)

'''
;
