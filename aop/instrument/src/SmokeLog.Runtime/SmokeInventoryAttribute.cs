using System;

namespace SmokeLog;

/// <summary>Alle geïnstrumenteerde members van een type. Wordt door de aspect gezet.</summary>
[AttributeUsage(AttributeTargets.Class | AttributeTargets.Struct, Inherited = false)]
public sealed class SmokeInventoryAttribute : Attribute
{
    public SmokeInventoryAttribute(string[] members) => Members = members;

    public string[] Members { get; }
}
