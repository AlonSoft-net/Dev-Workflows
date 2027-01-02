using System.Text.Json.Serialization;

namespace AlonSoft.DevWorkflows.Contracts.Documents;

/// <summary>
/// What <c>documents.check</c> found: the documents it read, the links they give, and each problem, or the refusal
/// that kept it from checking.
/// </summary>
/// <param name="Documents">The number of Markdown documents read.</param>
/// <param name="Links">The number of links the documents give outside their code.</param>
/// <param name="Problems">Each link that doesn't resolve, and each other problem the check found, in document order.</param>
/// <param name="Error">The refusal that kept the check from reading the repository, or null where it read it.</param>
public sealed record DocumentsCheckResult(
    int Documents,
    int Links,
    IReadOnlyList<DocumentProblem> Problems,
    DocumentsCheckError? Error)
{
    /// <summary>The version of this contract's shape.</summary>
    [JsonPropertyOrder(-1)]
    public int SchemaVersion => 1;

    /// <summary>Whether the check read the repository and found no problem.</summary>
    [JsonPropertyOrder(-1)]
    public bool Passed => Error is null && Problems.Count == 0;
}

/// <summary>A problem the documents check found.</summary>
/// <param name="Kind">What kind of problem it is.</param>
/// <param name="Document">The document it's in, relative to the root with forward slashes, or null for one of no document.</param>
/// <param name="Line">The line, counted from 1, that the link starts on, or null for one of no link.</param>
/// <param name="Target">The link's target as the document gives it, or null for one of no link.</param>
/// <param name="Message">What's wrong, naming where, as a reader fixes it.</param>
public sealed record DocumentProblem(DocumentProblemKind Kind, string? Document, int? Line, string? Target, string Message);

/// <summary>The refusal that kept the documents check from reading the repository.</summary>
/// <param name="Kind">Why it refused.</param>
/// <param name="Message">What was wrong, naming where.</param>
public sealed record DocumentsCheckError(DocumentsCheckErrorKind Kind, string Message);

/// <summary>The kinds of problem the documents check finds.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<DocumentProblemKind>))]
public enum DocumentProblemKind
{
    /// <summary>A link names a file or a folder that doesn't exist, at the ref it names where it names one.</summary>
    [JsonStringEnumMemberName("missing-path")]
    MissingPath,

    /// <summary>A link names an anchor its document doesn't have.</summary>
    [JsonStringEnumMemberName("missing-anchor")]
    MissingAnchor,

    /// <summary>A line link names a line past its file's end.</summary>
    [JsonStringEnumMemberName("missing-line")]
    MissingLine,

    /// <summary>A link into the repository names a ref its history doesn't hold.</summary>
    [JsonStringEnumMemberName("missing-ref")]
    MissingRef,

    /// <summary>A pinned document links into the repository at a ref other than its release.</summary>
    [JsonStringEnumMemberName("pinned-ref")]
    PinnedRef,

    /// <summary>A pinned document links relatively outside what's installed with it.</summary>
    [JsonStringEnumMemberName("pinned-relative")]
    PinnedRelative,

    /// <summary>A pinned path names no document the check reads, or names the root.</summary>
    [JsonStringEnumMemberName("pinned-path")]
    PinnedPath,

    /// <summary>The root holds no Markdown document.</summary>
    [JsonStringEnumMemberName("no-documents")]
    NoDocuments,
}

/// <summary>Why the documents check refused to read the repository.</summary>
[JsonConverter(typeof(JsonStringEnumConverter<DocumentsCheckErrorKind>))]
public enum DocumentsCheckErrorKind
{
    /// <summary>The root isn't a folder that exists.</summary>
    [JsonStringEnumMemberName("root-not-found")]
    RootNotFound,

    /// <summary>The repository the root is in, its history or a file it holds, couldn't be read.</summary>
    [JsonStringEnumMemberName("repository-unreadable")]
    RepositoryUnreadable,

    /// <summary>Git, which reads the repository, didn't start.</summary>
    [JsonStringEnumMemberName("git-unavailable")]
    GitUnavailable,
}
