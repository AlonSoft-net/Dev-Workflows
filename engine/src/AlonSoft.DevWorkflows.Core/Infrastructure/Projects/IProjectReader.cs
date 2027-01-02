namespace AlonSoft.DevWorkflows.Core.Infrastructure.Projects;

/// <summary>Reads which project a folder is in.</summary>
public interface IProjectReader
{
    /// <summary>
    /// Reads the project the folder given is in: the repository it's in, the same for each of the repository's worktrees
    /// and folders, or the folder itself where it's in none, as a full path in the platform's case rules.
    /// </summary>
    /// <param name="folder">The folder.</param>
    /// <exception cref="Repositories.RepositoryReadException">The folder, or a file of git's it reads, can't be read.</exception>
    string ReadProject(string folder);
}
