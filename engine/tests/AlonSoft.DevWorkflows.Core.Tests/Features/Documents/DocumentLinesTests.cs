using System.Text;
using AlonSoft.DevWorkflows.Core.Features.Documents;

namespace AlonSoft.DevWorkflows.Core.Tests.Features.Documents;

public sealed class DocumentLinesTests
{
    [Theory]
    [InlineData("", 0)]
    [InlineData("a", 1)]
    [InlineData("a\n", 1)]
    [InlineData("a\n\n", 2)]
    [InlineData("a\r\nb\rc\nd", 4)]
    [InlineData("\uFEFFa\n", 1)]
    public void CountsLinesAsDotNetReadsAFile(string text, int expected)
    {
        byte[] bytes = Encoding.UTF8.GetBytes(text);

        Assert.Equal((expected, expected), (DocumentLines.CountLines(bytes), DocumentLines.Read(bytes).Count));
    }
}
