#nullable enable
namespace Simpl.Models;

/// <summary>(0.3.128) The school's current courses since the student last chose theirs (termCheck): the names of the ones
/// added (a new term begun) and gone (a term ended), and the added ones' ids (marked New in the setup).</summary>
public sealed class TermChange
{
    public bool Changed { get; set; }
    public List<string> Added { get; set; } = new();
    public List<string> Removed { get; set; } = new();
    public List<string>? AddedIds { get; set; }
}
